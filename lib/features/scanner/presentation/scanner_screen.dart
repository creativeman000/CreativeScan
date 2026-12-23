import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' hide DocumentBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/features/crop_editor/presentation/scan_editor_screen.dart';
import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/batch_scanning/scan_session_repository.dart';
import 'package:creative_scan/features/scanner/camera/camera_coordinate_mapper.dart';
import 'package:creative_scan/features/scanner/capture/auto_capture_controller.dart';
import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';
import 'package:creative_scan/features/scanner/processing/scanner_worker.dart';
import 'package:creative_scan/features/scanner/quality/capture_quality_analyzer.dart';
import 'package:creative_scan/features/scanner/tracking/corner_tracker.dart';

/// Production Smart Scanner Screen integrating:
/// - [SmartDocumentDetector] (primary + dark-on-light fallback)
/// - [CornerTracker] (EMA smoothing, miss-frame hysteresis, outlier rejection)
/// - [CaptureQualityAnalyzer] (blur, exposure, glare, size, corners, stability)
/// - [AutoCaptureController] (8-state machine + duplicate-page guard)
/// - [CameraCoordinateMapper] (exact `BoxFit.cover` + sensor orientation mapping)
/// - [scanSessionProvider] (preserves multi-page batches across interruptions)
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const <CameraDescription>[];
  int _selectedCameraIndex = 0;

  final CornerTracker _tracker = CornerTracker();
  final CaptureQualityAnalyzer _qualityAnalyzer =
      const CaptureQualityAnalyzer();
  final AutoCaptureController _autoCapture = AutoCaptureController();
  ScannerWorker? _worker;

  ScanMode _mode = ScanMode.document;
  FlashMode _flashMode = FlashMode.off;
  bool _autoScan = true;
  bool _batchMode = false;
  bool _initializing = true;
  bool _capturing = false;
  bool _importing = false;
  bool _streaming = false;
  bool _detectBusy = false;
  bool _flashConfirm = false;
  String? _cameraError;

  DocumentBoundary? _displayBoundary;
  QualityGuidance _guidance = QualityGuidance.searching;
  bool _isReadyGreen = false;
  bool _isUnstableOrange = false;
  double _stabilityProgress = 0.0;
  DateTime _lastFrameTime = DateTime.fromMillisecondsSinceEpoch(0);
  int _droppedFrames = 0;
  double _lastLatencyMs = 0;
  Uint8List? _lastSceneSignature;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initWorkerAndCamera();
  }

  Future<void> _initWorkerAndCamera() async {
    try {
      final spawned = await ScannerWorker.spawn();
      if (!mounted) {
        await spawned.dispose();
        return;
      }
      _worker = spawned;
    } catch (_) {
      // Continue safely — manual capture remains fully available.
    }
    if (mounted) await _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopStreamSafely();
    _controller?.dispose();
    _worker?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final current = _controller;
    if (current == null || !current.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _stopStreamSafely();
      current.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _startController(_selectedCameraIndex);
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _cameraError = null;
    });
    try {
      final list = await availableCameras();
      if (!mounted) return;
      if (list.isEmpty) {
        setState(() {
          _cameras = list;
          _initializing = false;
          _cameraError =
              'No camera detected. You can still import photos or PDFs below.';
        });
        return;
      }
      _cameras = list;
      final backIdx = list.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _selectedCameraIndex = backIdx >= 0 ? backIdx : 0;
      await _startController(_selectedCameraIndex);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _cameraError =
            'Camera permission is needed to scan. Allow it in phone settings, '
            'then tap Retry.';
      });
    }
  }

  Future<void> _startController(int index) async {
    await _stopStreamSafely();
    final old = _controller;
    _controller = null;
    await old?.dispose();

    final controller = CameraController(
      _cameras[index],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    try {
      await controller.initialize();
      try {
        await controller.setFlashMode(_flashMode);
      } catch (_) {}
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _tracker.reset();
      _autoCapture.reset();
      setState(() {
        _controller = controller;
        _initializing = false;
        _cameraError = null;
        _displayBoundary = null;
        _stabilityProgress = 0;
        _guidance = QualityGuidance.searching;
      });
      await _startEdgeStream(controller);
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _cameraError =
            'Could not start camera preview. Check camera permission and retry.';
      });
    }
  }

  Future<void> _startEdgeStream(CameraController controller) async {
    if (_streaming || !controller.value.isInitialized) return;
    try {
      _streaming = true;
      await controller.startImageStream(_onCameraFrame);
    } catch (_) {
      _streaming = false;
    }
  }

  void _onCameraFrame(CameraImage image) {
    if (_capturing || _importing) return;
    final worker = _worker;
    if (worker == null || worker.isDisposed) return;

    final now = DateTime.now();
    // Adaptive frame gating (~5 Hz on budget Android) + single-flight isolate lock.
    if (_detectBusy || now.difference(_lastFrameTime).inMilliseconds < 180) {
      _droppedFrames++;
      return;
    }
    if (image.planes.isEmpty) return;

    _detectBusy = true;
    _lastFrameTime = now;

    // Copy only the lightweight Y luminance plane for zero-jank isolate transfer.
    final yPlane = image.planes.first;
    final yCopy = Uint8List.fromList(yPlane.bytes);
    final rotation = _cameras[_selectedCameraIndex].sensorOrientation;
    final frameWidth = image.width;
    final frameHeight = image.height;
    final rowStride = yPlane.bytesPerRow;

    worker
        .analyzeLiveFrame(
          yBytes: yCopy,
          width: frameWidth,
          height: frameHeight,
          bytesPerRow: rowStride,
          sensorRotation: rotation,
        )
        .then((analysis) {
          if (!mounted || analysis.dropped || _capturing || _importing) return;

          final tracked = _tracker.update(analysis.candidate);
          _lastSceneSignature = analysis.sceneSignature;

          final quality = _qualityAnalyzer.analyze(
            frame: analysis.frame,
            boundary: tracked,
            isStable: _tracker.isStable,
          );

          final shouldCapture = _autoCapture.evaluate(
            boundary: tracked,
            quality: quality,
            sceneSignature: analysis.sceneSignature,
            now: DateTime.now(),
            autoCaptureEnabled: _autoScan,
          );

          _lastLatencyMs = analysis.latencyMs;

          setState(() {
            _displayBoundary = tracked;
            _guidance = _autoCapture.isAwaitingSceneChange && tracked != null
                ? QualityGuidance.documentDetected
                : quality.guidance;
            _stabilityProgress = _autoCapture.stabilityProgress;
            _isReadyGreen =
                tracked != null &&
                quality.isReadyForAutoCapture &&
                !_autoCapture.isAwaitingSceneChange;
            _isUnstableOrange =
                tracked != null && !quality.isReadyForAutoCapture;
          });

          if (shouldCapture) {
            _capturePhoto(autoTriggered: true);
          }
        })
        .catchError((_) {
          // Never crash the preview stream on a single dropped/bad frame.
        })
        .whenComplete(() {
          _detectBusy = false;
        });
  }

  Future<void> _stopStreamSafely() async {
    _worker?.cancelPendingLiveFrames();
    final c = _controller;
    if (c != null && _streaming) {
      try {
        await c.stopImageStream();
      } catch (_) {}
    }
    _streaming = false;
  }

  Future<void> _cycleFlash() async {
    const order = <FlashMode>[
      FlashMode.off,
      FlashMode.auto,
      FlashMode.torch,
      FlashMode.always,
    ];
    final next = order[(order.indexOf(_flashMode) + 1) % order.length];
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      setState(() => _flashMode = next);
      return;
    }
    try {
      await controller.setFlashMode(next);
      if (!mounted) return;
      setState(() => _flashMode = next);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Flash is not supported on this lens.')),
      );
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    final nextIndex = (_selectedCameraIndex + 1) % _cameras.length;
    setState(() {
      _selectedCameraIndex = nextIndex;
      _initializing = true;
      _flashMode = FlashMode.off;
    });
    await _startController(nextIndex);
  }

  Future<void> _capturePhoto({bool autoTriggered = false}) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }

    _autoCapture.markCapturing(sceneSignature: _lastSceneSignature);
    setState(() {
      _capturing = true;
      _flashConfirm = true;
    });
    HapticFeedback.mediumImpact();

    Future<void>.delayed(const Duration(milliseconds: 140), () {
      if (mounted) setState(() => _flashConfirm = false);
    });

    try {
      await _stopStreamSafely();
      final shot = await controller.takePicture();
      _autoCapture.markProcessing();

      if (!mounted) return;
      if (_batchMode) {
        ref
            .read(scanSessionProvider.notifier)
            .addPage(
              BatchCapturedPage(
                filePath: shot.path,
                capturedAt: DateTime.now(),
                autoCaptured: autoTriggered,
              ),
            );
        _autoCapture.markCompleted(DateTime.now());
        _tracker.reset();
        setState(() {
          _displayBoundary = null;
          _stabilityProgress = 0;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 900),
            content: Text(
              autoTriggered
                  ? 'Auto-captured page ${ref.read(scanSessionProvider).length}'
                  : 'Captured page ${ref.read(scanSessionProvider).length}',
            ),
          ),
        );
        await _startEdgeStream(controller);
      } else {
        final previewHint = _displayBoundary;
        final previewRaw = controller.value.previewSize;
        final previewPortraitAspect =
            (previewRaw != null && previewRaw.width > 0)
            ? (previewRaw.height / previewRaw.width)
            : null;
        _autoCapture.markCompleted(DateTime.now());
        await _saveAndOpenEditor(
          <XFile>[shot],
          autoDetect: true,
          previewBoundary: previewHint,
          previewAspectRatio: previewPortraitAspect,
        );
      }
    } catch (_) {
      _autoCapture.markFailed(DateTime.now());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not capture photo. Try again.')),
      );
      if (controller.value.isInitialized) {
        await _startEdgeStream(controller);
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _saveBatch() async {
    final session = ref.read(scanSessionProvider);
    if (session.isEmpty) return;
    final files = session.map((e) => XFile(e.filePath)).toList(growable: false);
    await _saveAndOpenEditor(files, autoDetect: false);
  }

  Future<void> _saveAndOpenEditor(
    List<XFile> files, {
    required bool autoDetect,
    DocumentBoundary? previewBoundary,
    double? previewAspectRatio,
  }) async {
    if (files.isEmpty) return;
    setState(() => _importing = true);
    try {
      final importer = ref.read(documentImportServiceProvider);
      final doc = await importer.saveCapturedPages(files, mode: _mode);
      ref.invalidate(storageUsageProvider);
      ref.read(scanSessionProvider.notifier).clear();
      if (!mounted || doc == null) return;

      final pages = await ref
          .read(documentRepositoryProvider)
          .getPagesForDocument(doc.id);
      if (!mounted) return;

      if (pages.length == 1) {
        await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => ScanEditorScreen(
              documentTitle: doc.title,
              page: pages.first,
              autoDetectOnOpen: autoDetect,
              initialBoundary: previewBoundary,
              previewAspectRatio: previewAspectRatio,
            ),
          ),
        );
        if (!mounted) return;
      }
      context.push('${AppRoutes.documentDetail}/${doc.id}');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save scanned page.')),
      );
    } finally {
      if (mounted) {
        setState(() => _importing = false);
        final c = _controller;
        if (c != null && c.value.isInitialized) {
          await _startEdgeStream(c);
        }
      }
    }
  }

  Future<void> _importGallery() async {
    if (_importing) return;
    await _stopStreamSafely();
    setState(() => _importing = true);
    try {
      final doc = await ref
          .read(documentImportServiceProvider)
          .importFromGallery();
      ref.invalidate(storageUsageProvider);
      if (!mounted || doc == null) return;
      final pages = await ref
          .read(documentRepositoryProvider)
          .getPagesForDocument(doc.id);
      if (!mounted) return;
      if (pages.length == 1) {
        await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => ScanEditorScreen(
              documentTitle: doc.title,
              page: pages.first,
              autoDetectOnOpen: true,
            ),
          ),
        );
        if (!mounted) return;
      }
      context.push('${AppRoutes.documentDetail}/${doc.id}');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not import gallery images.')),
      );
    } finally {
      if (mounted) {
        setState(() => _importing = false);
        final c = _controller;
        if (c != null && c.value.isInitialized) {
          await _startEdgeStream(c);
        }
      }
    }
  }

  Future<void> _importPdf() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final doc = await ref.read(documentImportServiceProvider).importPdfFile();
      ref.invalidate(storageUsageProvider);
      if (!mounted || doc == null) return;
      context.push('${AppRoutes.documentDetail}/${doc.id}');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not import PDF file.')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  IconData get _flashIcon => switch (_flashMode) {
    FlashMode.off => Icons.flash_off_rounded,
    FlashMode.auto => Icons.flash_auto_rounded,
    FlashMode.torch => Icons.highlight_rounded,
    FlashMode.always => Icons.flash_on_rounded,
  };

  Color get _overlayColor {
    if (_isReadyGreen) return const Color(0xFF10B981); // Green: ready
    if (_isUnstableOrange) return const Color(0xFFF59E0B); // Orange: adjust
    return AppColors.primaryGlow; // Blue: detecting
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final hasLivePreview = controller != null && controller.value.isInitialized;
    final session = ref.watch(scanSessionProvider);
    final isFront =
        hasLivePreview &&
        _cameras[_selectedCameraIndex].lensDirection ==
            CameraLensDirection.front;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: Flash, Auto/Manual, Switch
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  _GlassIconButton(
                    icon: _flashIcon,
                    tooltip: 'Toggle flash',
                    active: _flashMode != FlashMode.off,
                    onTap: _cycleFlash,
                  ),
                  const Spacer(),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Auto')),
                      ButtonSegment(value: false, label: Text('Manual')),
                    ],
                    selected: <bool>{_autoScan},
                    onSelectionChanged: (s) {
                      setState(() {
                        _autoScan = s.first;
                        _stabilityProgress = 0;
                      });
                    },
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: Colors.white,
                      selectedBackgroundColor: AppColors.primaryContainer,
                      selectedForegroundColor: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  if (_cameras.length > 1)
                    _GlassIconButton(
                      icon: Icons.cameraswitch_outlined,
                      tooltip: 'Switch camera',
                      onTap: _switchCamera,
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ),

            // Viewfinder + coordinate-mapped live boundary overlay
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final viewport = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      final previewRaw = controller?.value.previewSize;
                      final previewPortrait = previewRaw == null
                          ? viewport
                          : Size(previewRaw.height, previewRaw.width);

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_initializing)
                            const ColoredBox(
                              color: Color(0xFF131926),
                              child: Center(
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                ),
                              ),
                            )
                          else if (hasLivePreview)
                            FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: previewPortrait.width,
                                height: previewPortrait.height,
                                child: CameraPreview(controller),
                              ),
                            )
                          else
                            ColoredBox(
                              color: const Color(0xFF131926),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.xl),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.no_photography_outlined,
                                        color: Colors.white70,
                                        size: 48,
                                      ),
                                      const SizedBox(height: AppSpacing.md),
                                      Text(
                                        _cameraError ?? 'Camera unavailable',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: AppSpacing.md),
                                      FilledButton.icon(
                                        onPressed: _initCamera,
                                        icon: const Icon(Icons.refresh_rounded),
                                        label: const Text('Retry Camera'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (hasLivePreview && _displayBoundary != null)
                            IgnorePointer(
                              child: CustomPaint(
                                painter: _MappedBoundaryPainter(
                                  points:
                                      CameraCoordinateMapper.mapBoundaryToViewport(
                                        boundary: _displayBoundary!,
                                        previewSizePortrait: previewPortrait,
                                        viewportSize: viewport,
                                        mirrorHorizontal: isFront,
                                      ),
                                  color: _overlayColor,
                                ),
                              ),
                            ),
                          if (hasLivePreview)
                            Positioned(
                              top: 14,
                              left: 16,
                              right: 16,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _guidance.message,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_flashConfirm)
                            ColoredBox(
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          if (_importing)
                            ColoredBox(
                              color: Colors.black.withValues(alpha: 0.6),
                              child: const Center(
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          if (_batchMode && session.isNotEmpty)
                            Positioned(
                              left: 12,
                              bottom: 12,
                              child: Container(
                                width: 46,
                                height: 60,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Image.file(
                                  File(session.last.filePath),
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          if (_batchMode && session.isNotEmpty)
                            Positioned(
                              right: 12,
                              bottom: 12,
                              child: FilledButton.icon(
                                onPressed: _importing ? null : _saveBatch,
                                icon: const Icon(Icons.check_rounded),
                                label: Text('Done (${session.length})'),
                              ),
                            ),
                          // Subtle latency readout for performance verification
                          if (hasLivePreview && _lastLatencyMs > 0)
                            Positioned(
                              left: 12,
                              top: 52,
                              child: Opacity(
                                opacity: 0.55,
                                child: Text(
                                  '${_lastLatencyMs.toStringAsFixed(0)} ms · drop $_droppedFrames',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),

            const SizedBox(height: AppSpacing.sm),

            // Mode strip (Document prioritized)
            SizedBox(
              height: 40,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                scrollDirection: Axis.horizontal,
                itemCount: ScanMode.values.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final mode = ScanMode.values[index];
                  final selected = _mode == mode;
                  return ChoiceChip(
                    label: Text(mode.label),
                    selected: selected,
                    onSelected: (_) => setState(() => _mode = mode),
                    selectedColor: AppColors.primaryContainer,
                    backgroundColor: const Color(0xFF1A2233),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide.none,
                  );
                },
              ),
            ),

            // Bottom dock with circular stabilizing progress ring around shutter
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _DockButton(
                    icon: Icons.photo_library_outlined,
                    label: 'Gallery',
                    onTap: _importing ? null : _importGallery,
                  ),
                  _DockButton(
                    icon: Icons.picture_as_pdf_outlined,
                    label: 'PDF',
                    onTap: _importing ? null : _importPdf,
                  ),
                  GestureDetector(
                    onTap: hasLivePreview && !_capturing && !_importing
                        ? () => _capturePhoto(autoTriggered: false)
                        : null,
                    child: SizedBox(
                      width: 78,
                      height: 78,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 78,
                            height: 78,
                            child: CircularProgressIndicator(
                              value: _autoScan && _stabilityProgress > 0
                                  ? _stabilityProgress
                                  : 0,
                              strokeWidth: 4,
                              color: const Color(0xFF10B981),
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _capturing
                                  ? const Color(0xFF10B981)
                                  : (hasLivePreview
                                        ? AppColors.primaryContainer
                                        : Colors.white24),
                            ),
                            child: _capturing
                                ? const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.camera_alt_rounded,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _DockButton(
                    icon: _batchMode
                        ? Icons.layers_rounded
                        : Icons.layers_outlined,
                    label: _batchMode ? 'Pages ${session.length}' : 'Multi',
                    active: _batchMode,
                    onTap: () => setState(() => _batchMode = !_batchMode),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MappedBoundaryPainter extends CustomPainter {
  const _MappedBoundaryPainter({required this.points, required this.color});

  final List<Offset> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length != 4) return;
    final path = Path()
      ..moveTo(points[0].dx, points[0].dy)
      ..lineTo(points[1].dx, points[1].dy)
      ..lineTo(points[2].dx, points[2].dy)
      ..lineTo(points[3].dx, points[3].dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.16)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );

    for (final pt in points) {
      canvas.drawCircle(pt, 9, Paint()..color = Colors.white);
      canvas.drawCircle(pt, 5.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _MappedBoundaryPainter old) =>
      old.color != color || old.points != points;
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: active
            ? AppColors.primaryContainer
            : Colors.white.withValues(alpha: 0.14),
        foregroundColor: Colors.white,
      ),
      icon: Icon(icon),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: active
                  ? AppColors.primaryContainer
                  : Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
