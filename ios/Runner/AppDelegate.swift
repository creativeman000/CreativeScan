import Flutter
import PDFKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let pdfQueue = DispatchQueue(label: "com.creativescan.app.pdf_renderer", qos: .userInitiated)
  private var pdfChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.creativescan.app/pdf_renderer",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handlePdfMethod(call: call, result: result)
      }
      pdfChannel = channel
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Read-only PDFKit bridge mirroring Android PdfRendererChannel.
  /// NOTE: Requires macOS + Xcode compilation check for final iOS QA.
  private func handlePdfMethod(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let filePath = args["filePath"] as? String,
          !filePath.isEmpty else {
      result(FlutterError(code: "INVALID_ARG", message: "filePath is required", details: nil))
      return
    }

    switch call.method {
    case "getPdfInfo":
      pdfQueue.async {
        autoreleasepool {
          let url = URL(fileURLWithPath: filePath)
          guard let doc = PDFDocument(url: url) else {
            DispatchQueue.main.async {
              result(FlutterError(code: "PDF_ERROR", message: "Unable to open PDF", details: nil))
            }
            return
          }
          if doc.isLocked {
            DispatchQueue.main.async {
              result(FlutterError(code: "LOCKED_PDF", message: "Password-protected PDF", details: nil))
            }
            return
          }
          let count = doc.pageCount
          var pages: [[String: Any]] = []
          pages.reserveCapacity(count)
          for i in 0..<count {
            guard let page = doc.page(at: i) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            pages.append([
              "index": i,
              "width": Double(bounds.width),
              "height": Double(bounds.height),
            ])
          }
          DispatchQueue.main.async {
            result([
              "pageCount": count,
              "pages": pages,
            ])
          }
        }
      }

    case "renderPage":
      let pageIndex = (args["pageIndex"] as? Int) ?? 0
      let maxDimension = min(4096, max(128, (args["maxDimension"] as? Int) ?? 1600))
      pdfQueue.async {
        autoreleasepool {
          let url = URL(fileURLWithPath: filePath)
          guard let doc = PDFDocument(url: url) else {
            DispatchQueue.main.async {
              result(FlutterError(code: "PDF_ERROR", message: "Unable to open PDF", details: nil))
            }
            return
          }
          if doc.isLocked {
            DispatchQueue.main.async {
              result(FlutterError(code: "LOCKED_PDF", message: "Password-protected PDF", details: nil))
            }
            return
          }
          guard pageIndex >= 0, pageIndex < doc.pageCount, let page = doc.page(at: pageIndex) else {
            DispatchQueue.main.async {
              result(FlutterError(code: "OUT_OF_RANGE", message: "Invalid pageIndex", details: nil))
            }
            return
          }
          let media = page.bounds(for: .mediaBox)
          let longEdge = max(1.0, max(media.width, media.height))
          let scale = min(4.0, CGFloat(maxDimension) / longEdge)
          let targetSize = CGSize(
            width: max(1.0, (media.width * scale).rounded()),
            height: max(1.0, (media.height * scale).rounded())
          )
          let renderer = UIGraphicsImageRenderer(size: targetSize)
          let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            ctx.cgContext.translateBy(x: 0, y: targetSize.height)
            ctx.cgContext.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: ctx.cgContext)
          }
          guard let pngData = image.pngData() else {
            DispatchQueue.main.async {
              result(FlutterError(code: "PDF_RENDER_ERROR", message: "PNG encoding failed", details: nil))
            }
            return
          }
          let typed = FlutterStandardTypedData(bytes: pngData)
          DispatchQueue.main.async {
            result(typed)
          }
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
