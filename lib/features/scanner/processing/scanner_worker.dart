import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/detection_config.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';
import 'package:creative_scan/features/scanner/perspective/perspective_corrector.dart';

/// Serializable live-frame analysis result returned from [ScannerWorker].
class LiveFrameAnalysis {
  const LiveFrameAnalysis({
    required this.generation,
    required this.frame,
    required this.candidate,
    required this.sceneSignature,
    required this.latencyMs,
    required this.dropped,
  });

  final int generation;
  final GrayscaleFrame frame;
  final DocumentCandidate? candidate;
  final Uint8List sceneSignature;
  final double latencyMs;
  final bool dropped;
}

/// Persistent single background Dart [Isolate] for all scanner CPU work:
/// - Live camera YUV420 luma detection (drops stale frames via generation counter)
/// - Full-resolution still-image universal detection
/// - Perspective transformation (homography + bilinear warp)
///
/// Spawns **one** worker isolate for the lifetime of the scanner screen and
/// cleanly disposes it on exit.
class ScannerWorker {
  ScannerWorker._(this._isolate, this._sendPort, this._receivePort);

  final Isolate _isolate;
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};

  int _nextId = 1;
  int _latestLiveGeneration = 0;
  bool _disposed = false;
  late final StreamSubscription<Object?> _subscription;

  bool get isDisposed => _disposed;

  /// Spawns and initializes the persistent background worker isolate.
  static Future<ScannerWorker> spawn() async {
    final receivePort = ReceivePort();
    final isolate = await Isolate.spawn<SendPort>(
      _workerEntryPoint,
      receivePort.sendPort,
      debugName: 'CreativeScan.ScannerWorker',
    );
    final handshake = Completer<SendPort>();
    ScannerWorker? worker;
    final sub = receivePort.listen((Object? message) {
      if (!handshake.isCompleted && message is SendPort) {
        handshake.complete(message);
        return;
      }
      worker?._handleMessage(message);
    });

    final sendPort = await handshake.future;
    worker = ScannerWorker._(isolate, sendPort, receivePort);
    worker._subscription = sub;
    return worker;
  }

  void _handleMessage(Object? message) {
    if (message is! Map<Object?, Object?>) return;
    final id = message['id'] as int?;
    if (id == null) return;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    final error = message['error'] as String?;
    if (error != null) {
      completer.completeError(StateError(error));
    } else {
      completer.complete(message['result']);
    }
  }

  /// Cancels any queued live-frame work by advancing the generation counter.
  void cancelPendingLiveFrames() {
    _latestLiveGeneration++;
  }

  /// Analyzes a live YUV420 Y-plane frame off the UI thread.
  /// Automatically marks superseded frames as dropped without throwing.
  Future<LiveFrameAnalysis> analyzeLiveFrame({
    required Uint8List yBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required int sensorRotation,
    DetectionConfig config = const DetectionConfig.liveFast(),
  }) async {
    if (_disposed) {
      return LiveFrameAnalysis(
        generation: _latestLiveGeneration,
        frame: GrayscaleFrame(pixels: Uint8List(0), width: 0, height: 0),
        candidate: null,
        sceneSignature: Uint8List(64),
        latencyMs: 0,
        dropped: true,
      );
    }

    final gen = ++_latestLiveGeneration;
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;

    // Transfer bytes safely into the worker isolate.
    _sendPort.send(<String, Object?>{
      'id': id,
      'cmd': 'live',
      'gen': gen,
      'yBytes': TransferableTypedData.fromList(<Uint8List>[yBytes]),
      'width': width,
      'height': height,
      'bytesPerRow': bytesPerRow,
      'sensorRotation': sensorRotation,
      'maxLongEdge': config.liveLongEdge,
      'minConfidence': config.minConfidence,
    });

    final result = await completer.future as LiveFrameAnalysis;
    if (result.generation < _latestLiveGeneration) {
      return LiveFrameAnalysis(
        generation: result.generation,
        frame: result.frame,
        candidate: null,
        sceneSignature: result.sceneSignature,
        latencyMs: result.latencyMs,
        dropped: true,
      );
    }
    return result;
  }

  /// Runs universal multi-strategy document detection on full-res image bytes.
  Future<DetectionResult> detectStillImage({
    required Uint8List imageBytes,
    DetectionConfig config = const DetectionConfig(),
  }) async {
    if (_disposed) {
      return DetectionResult(
        bestCandidate: null,
        candidates: const <DocumentCandidate>[],
        latencyMs: 0,
        fallbackToManualCrop: true,
        mode: config.mode,
        reason: 'Scanner worker disposed',
      );
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;

    _sendPort.send(<String, Object?>{
      'id': id,
      'cmd': 'still',
      'imageBytes': TransferableTypedData.fromList(<Uint8List>[imageBytes]),
      'maxLongEdge': config.stillLongEdge,
      'mode': config.mode.index,
      'minConfidence': config.minConfidence,
    });

    return (await completer.future) as DetectionResult;
  }

  /// Runs perspective transformation on full-resolution image bytes.
  Future<Uint8List> warpPerspective({
    required Uint8List sourceBytes,
    required DocumentBoundary boundary,
    int jpegQuality = 90,
    DetectionMode targetMode = DetectionMode.freeFormat,
    int maxOutputLongEdge = 4800,
  }) async {
    if (_disposed) return sourceBytes;
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;

    _sendPort.send(<String, Object?>{
      'id': id,
      'cmd': 'warp',
      'sourceBytes': TransferableTypedData.fromList(<Uint8List>[sourceBytes]),
      'boundary': boundary,
      'jpegQuality': jpegQuality,
      'targetMode': targetMode.index,
      'maxOutputLongEdge': maxOutputLongEdge,
    });

    return (await completer.future) as Uint8List;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('ScannerWorker disposed'));
      }
    }
    _pending.clear();
    await _subscription.cancel();
    _receivePort.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

void _workerEntryPoint(SendPort mainPort) {
  final port = ReceivePort();
  mainPort.send(port.sendPort);

  port.listen((Object? raw) {
    if (raw is! Map<Object?, Object?>) return;
    final id = raw['id'] as int?;
    final cmd = raw['cmd'] as String?;
    if (id == null || cmd == null) return;

    try {
      switch (cmd) {
        case 'live':
          final sw = Stopwatch()..start();
          final yData = (raw['yBytes']! as TransferableTypedData)
              .materialize()
              .asUint8List();
          final config = const DetectionConfig.liveFast().copyWith(
            liveLongEdge: (raw['maxLongEdge'] as int?) ?? 72,
            minConfidence: (raw['minConfidence'] as double?) ?? 0.46,
          );
          final frame = SmartDocumentDetector.fromLumaPlane(
            yBytes: yData,
            width: raw['width']! as int,
            height: raw['height']! as int,
            bytesPerRow: raw['bytesPerRow']! as int,
            sensorRotation: raw['sensorRotation']! as int,
            maxLongEdge: config.liveLongEdge,
          );
          final candidate = SmartDocumentDetector(
            config: config,
          ).detectBest(frame);
          final signature = SmartDocumentDetector.computeSceneSignature(frame);
          sw.stop();
          mainPort.send(<String, Object?>{
            'id': id,
            'result': LiveFrameAnalysis(
              generation: (raw['gen'] as int?) ?? 0,
              frame: frame,
              candidate: candidate,
              sceneSignature: signature,
              latencyMs: sw.elapsedMicroseconds / 1000.0,
              dropped: false,
            ),
          });
        case 'still':
          final bytes = (raw['imageBytes']! as TransferableTypedData)
              .materialize()
              .asUint8List();
          final modeIdx = (raw['mode'] as int?) ?? 0;
          final config = DetectionConfig(
            mode: DetectionMode
                .values[modeIdx.clamp(0, DetectionMode.values.length - 1)],
            stillLongEdge: (raw['maxLongEdge'] as int?) ?? 160,
            minConfidence: (raw['minConfidence'] as double?) ?? 0.42,
          );
          final frame = SmartDocumentDetector.fromImageBytes(
            bytes,
            maxLongEdge: config.stillLongEdge,
          );
          final result = SmartDocumentDetector(config: config).detect(frame);
          mainPort.send(<String, Object?>{'id': id, 'result': result});
        case 'warp':
          final bytes = (raw['sourceBytes']! as TransferableTypedData)
              .materialize()
              .asUint8List();
          final boundary = raw['boundary']! as DocumentBoundary;
          final modeIdx =
              (raw['targetMode'] as int?) ?? DetectionMode.freeFormat.index;
          final warped = PerspectiveCorrector.correctSync(
            sourceBytes: bytes,
            boundary: boundary,
            jpegQuality: (raw['jpegQuality'] as int?) ?? 90,
            options: PerspectiveOptions(
              targetMode: DetectionMode
                  .values[modeIdx.clamp(0, DetectionMode.values.length - 1)],
              maxOutputLongEdge: (raw['maxOutputLongEdge'] as int?) ?? 4800,
            ),
          );
          mainPort.send(<String, Object?>{'id': id, 'result': warped});
      }
    } catch (e) {
      mainPort.send(<String, Object?>{'id': id, 'error': e.toString()});
    }
  });
}
