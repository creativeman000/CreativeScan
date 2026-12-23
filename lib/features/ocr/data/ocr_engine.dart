import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Supported offline OCR languages (Devanagari covers both Hindi & Marathi).
enum OcrLanguage {
  english('English', TextRecognitionScript.latin),
  hindi('Hindi (हिन्दी)', TextRecognitionScript.devanagiri),
  marathi('Marathi (मराठी)', TextRecognitionScript.devanagiri);

  const OcrLanguage(this.label, this.mlKitScript);
  final String label;
  final TextRecognitionScript mlKitScript;
}

/// OCR result for one scanned page (always stored locally).
class PageOcrResult {
  const PageOcrResult({
    required this.pageIndex,
    required this.language,
    required this.text,
    required this.processedOffline,
  });

  final int pageIndex;
  final OcrLanguage language;
  final String text;
  final bool processedOffline;
}

/// Contract for offline on-device OCR engines.
abstract interface class OcrEngine {
  Future<PageOcrResult> recognizePage({
    required String imagePath,
    required int pageIndex,
    required OcrLanguage language,
  });
}

/// On-device Google ML Kit OCR engine supporting Latin (English) and
/// Devanagari (Hindi & Marathi). Never sends images to remote OCR servers.
///
/// Note: Handwriting recognition accuracy varies significantly by script and
/// neatness; always present extracted text for user review/editing.
class MlKitOnDeviceOcrEngine implements OcrEngine {
  const MlKitOnDeviceOcrEngine();

  @override
  Future<PageOcrResult> recognizePage({
    required String imagePath,
    required int pageIndex,
    required OcrLanguage language,
  }) async {
    final recognizer = TextRecognizer(script: language.mlKitScript);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);
      return PageOcrResult(
        pageIndex: pageIndex,
        language: language,
        text: recognized.text,
        processedOffline: true,
      );
    } finally {
      await recognizer.close();
    }
  }
}
