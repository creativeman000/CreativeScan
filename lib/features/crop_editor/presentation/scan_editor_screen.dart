import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/features/image_enhancement/data/image_processing_service.dart';
import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/ocr/presentation/ocr_screen.dart';
import 'package:creative_scan/features/scanner/camera/camera_coordinate_mapper.dart';
import 'package:creative_scan/features/scanner/domain/detection_config.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

enum _EditorTab { crop, filters, adjust, text }

/// Upgraded Scan Editor with:
/// - Exact `computeContainRect` image-mapped draggable 4-corner handles
/// - Magnified corner indicator while dragging
/// - True 4-point inverse-homography perspective correction on Save
/// - Before/After quick compare toggle
/// - Rotate Left/Right, Flip, Full Image, Reset, Auto Detect
/// - 8 Filters + Brightness, Contrast, Saturation, Sharpness, Shadow Fix, Whiten
/// - Stamped Text Note + Offline OCR
class ScanEditorScreen extends ConsumerStatefulWidget {
  const ScanEditorScreen({
    required this.documentTitle,
    required this.page,
    this.autoDetectOnOpen = false,
    this.initialBoundary,
    this.previewAspectRatio,
    super.key,
  });

  final String documentTitle;
  final DocumentPageRecord page;
  final bool autoDetectOnOpen;
  final DocumentBoundary? initialBoundary;
  final double? previewAspectRatio;

  @override
  ConsumerState<ScanEditorScreen> createState() => _ScanEditorScreenState();
}

class _ScanEditorScreenState extends ConsumerState<ScanEditorScreen> {
  _EditorTab _tab = _EditorTab.crop;
  late DocumentQuad _quad;
  late EnhancementOptions _options;
  late int _rotationDegrees;
  bool _flipHorizontal = false;
  bool _applyCropOnSave = false;
  bool _showOriginalCompare = false;
  String? _annotationText;
  bool _busy = false;
  String _status = 'Drag corners or tap Auto Detect';
  int _activeHandle = -1;
  Size? _imageNaturalSize;
  DetectionMode _outputMode = DetectionMode.freeFormat;
  bool _mappedPreviewHint = false;

  @override
  void initState() {
    super.initState();
    _quad = widget.initialBoundary?.toQuad() ?? DocumentQuad.fullFrame;
    _applyCropOnSave = widget.initialBoundary != null;
    _rotationDegrees = widget.page.rotationDegrees;
    _options = EnhancementOptions(
      filter: EnhancementFilter.values.firstWhere(
        (f) => f.name == widget.page.filterPreset,
        orElse: () => EnhancementFilter.original,
      ),
    );
    _resolveImageSize();
    if (widget.autoDetectOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runAutoDetect());
    }
  }

  Future<void> _resolveImageSize() async {
    try {
      final bytes = await File(widget.page.originalFilePath).readAsBytes();
      final decoded = await decodeImageFromList(bytes);
      if (!mounted) return;
      final naturalSize = Size(
        decoded.width.toDouble(),
        decoded.height.toDouble(),
      );
      setState(() {
        _imageNaturalSize = naturalSize;
        if (!_mappedPreviewHint &&
            widget.initialBoundary != null &&
            widget.previewAspectRatio != null &&
            naturalSize.height > 0) {
          final stillAspect = naturalSize.width / naturalSize.height;
          final remapped =
              CameraCoordinateMapper.mapPreviewBoundaryToStillImage(
                previewBoundary: widget.initialBoundary!,
                previewAspect: widget.previewAspectRatio!,
                stillAspect: stillAspect,
              );
          _quad = remapped.toQuad();
          _mappedPreviewHint = true;
        }
      });
    } catch (_) {}
  }

  Future<void> _runAutoDetect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Detecting document edges...';
    });
    try {
      final bytes = await File(widget.page.originalFilePath).readAsBytes();
      final result = await const ImageProcessingService().detectDocument(
        bytes,
        config: const DetectionConfig(mode: DetectionMode.autoDetect),
      );
      if (!mounted) return;
      if (result.hasReliableDetection && result.bestCandidate != null) {
        final cand = result.bestCandidate!;
        setState(() {
          _quad = cand.boundary.toQuad();
          _applyCropOnSave = true;
          _status =
              'Document locked (${(cand.score * 100).round()}%) — adjust corners if needed';
        });
      } else {
        setState(() {
          // Never silently clip 5% off every edge when no confident doc was found.
          if (!_applyCropOnSave) {
            _quad = DocumentBoundary.exactFullImage.toQuad();
          }
          _status = 'No clear edges found — drag corners or tap Full';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'Adjust corners manually');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _selectFullImage() {
    setState(() {
      _quad = const DocumentQuad(
        topLeft: NormalizedPoint(0, 0),
        topRight: NormalizedPoint(1, 0),
        bottomRight: NormalizedPoint(1, 1),
        bottomLeft: NormalizedPoint(0, 1),
      );
      _applyCropOnSave = false;
      _status = 'Full image selected';
    });
  }

  Future<void> _addTextNote() async {
    final controller = TextEditingController(text: _annotationText ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add text note on image'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. Verified copy, Receipt #42',
          ),
        ),
        actions: [
          if (_annotationText != null && _annotationText!.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    setState(() {
      _annotationText = result.isEmpty ? null : result;
      _status = result.isEmpty ? 'Text note removed' : 'Text note added';
    });
  }

  void _resetAll() {
    setState(() {
      _quad = DocumentQuad.fullFrame;
      _options = const EnhancementOptions();
      _rotationDegrees = 0;
      _flipHorizontal = false;
      _applyCropOnSave = false;
      _annotationText = null;
      _showOriginalCompare = false;
      _status = 'Reset to original';
    });
  }

  Future<void> _saveEdits() async {
    if (_busy) return;
    final boundary = DocumentBoundary.fromQuad(_quad);
    if (_applyCropOnSave && !boundary.isConvexAndValid) {
      setState(() => _status = 'Invalid crop shape — adjust corners first');
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Applying perspective crop and enhancements...';
    });
    try {
      final sourceBytes = await File(
        widget.page.originalFilePath,
      ).readAsBytes();
      final processed = await const ImageProcessingService()
          .processDocumentPage(
            sourceBytes: sourceBytes,
            options: _options,
            rotationDegrees: _rotationDegrees,
            flipHorizontal: _flipHorizontal,
            cropQuad: _applyCropOnSave ? boundary.toQuad() : null,
            annotationText: _annotationText,
            outputMode: _outputMode,
          );

      final docsDir = await ref
          .read(privateStorageServiceProvider)
          .documentsDirectory();
      final outPath =
          '${docsDir.path}${Platform.pathSeparator}${widget.page.id}_v3.jpg';
      await File(outPath).writeAsBytes(processed, flush: true);

      try {
        final thumbBytes = await const ImageProcessingService().createThumbnail(
          processed,
        );
        final thumbPath = widget.page.thumbnailFilePath;
        if (thumbPath != null) {
          await File(thumbPath).writeAsBytes(thumbBytes, flush: true);
        }
      } catch (_) {}

      await ref
          .read(documentRepositoryProvider)
          .updatePageProcessing(
            pageId: widget.page.id,
            processedFilePath: outPath,
            filterPreset: _options.filter.name,
            rotationDegrees: _rotationDegrees,
          );
      ref.invalidate(documentThumbnailProvider(widget.page.documentId));

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'Could not save edits. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _updateCorner(int index, Offset localPos, Rect imageRect) {
    final nx = ((localPos.dx - imageRect.left) / imageRect.width).clamp(
      0.0,
      1.0,
    );
    final ny = ((localPos.dy - imageRect.top) / imageRect.height).clamp(
      0.0,
      1.0,
    );
    final pt = NormalizedPoint(nx, ny);
    setState(() {
      _applyCropOnSave = true;
      _quad = switch (index) {
        0 => DocumentQuad(
          topLeft: pt,
          topRight: _quad.topRight,
          bottomRight: _quad.bottomRight,
          bottomLeft: _quad.bottomLeft,
        ),
        1 => DocumentQuad(
          topLeft: _quad.topLeft,
          topRight: pt,
          bottomRight: _quad.bottomRight,
          bottomLeft: _quad.bottomLeft,
        ),
        2 => DocumentQuad(
          topLeft: _quad.topLeft,
          topRight: _quad.topRight,
          bottomRight: pt,
          bottomLeft: _quad.bottomLeft,
        ),
        _ => DocumentQuad(
          topLeft: _quad.topLeft,
          topRight: _quad.topRight,
          bottomRight: _quad.bottomRight,
          bottomLeft: pt,
        ),
      };
    });
  }

  Rect _currentImageRect(Size containerSize) {
    final raw = _imageNaturalSize;
    if (raw == null) return Offset.zero & containerSize;
    final rotated = ((_rotationDegrees % 180) + 180) % 180 == 90;
    final effective = rotated ? Size(raw.height, raw.width) : raw;
    return CameraCoordinateMapper.computeContainRect(
      imageSize: effective,
      containerSize: containerSize,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorFilter = _showOriginalCompare
        ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
        : _previewColorFilter();

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        foregroundColor: Colors.white,
        title: const Text('Edit Scan'),
        actions: [
          IconButton(
            tooltip: 'Before / After',
            onPressed: () =>
                setState(() => _showOriginalCompare = !_showOriginalCompare),
            icon: Icon(
              _showOriginalCompare
                  ? Icons.compare_rounded
                  : Icons.compare_outlined,
              color: _showOriginalCompare
                  ? AppColors.scanBeamTeal
                  : Colors.white,
            ),
          ),
          IconButton(
            tooltip: 'Reset all',
            onPressed: _busy ? null : _resetAll,
            icon: const Icon(Icons.restart_alt_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _busy ? null : _saveEdits,
              child: const Text('Apply'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Text(
              _showOriginalCompare ? 'Showing original image' : _status,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final boxSize = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final imgRect = _currentImageRect(boxSize);

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.diagonal3Values(
                            _flipHorizontal ? -1.0 : 1.0,
                            1.0,
                            1.0,
                          ),
                          child: RotatedBox(
                            quarterTurns: (_rotationDegrees ~/ 90) % 4,
                            child: ColorFiltered(
                              colorFilter: colorFilter,
                              child: Image.file(
                                File(widget.page.originalFilePath),
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_tab == _EditorTab.crop && !_showOriginalCompare)
                        GestureDetector(
                          onPanStart: (details) {
                            final corners = _cornerOffsets(imgRect);
                            var best = -1;
                            var bestDist = 56.0;
                            for (var i = 0; i < corners.length; i++) {
                              final d =
                                  (details.localPosition - corners[i]).distance;
                              if (d < bestDist) {
                                bestDist = d;
                                best = i;
                              }
                            }
                            setState(() => _activeHandle = best);
                          },
                          onPanUpdate: (details) {
                            if (_activeHandle >= 0) {
                              _updateCorner(
                                _activeHandle,
                                details.localPosition,
                                imgRect,
                              );
                            }
                          },
                          onPanEnd: (_) => setState(() => _activeHandle = -1),
                          child: CustomPaint(
                            painter: _QuadOverlayPainter(
                              quad: _quad,
                              imageRect: imgRect,
                              activeIndex: _activeHandle,
                            ),
                          ),
                        ),
                      if (_activeHandle >= 0)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: _CornerMagnifierLoupe(
                            imageFile: File(widget.page.originalFilePath),
                            imageRect: imgRect,
                            cornerNormalized: _cornerNormalized(_activeHandle),
                            label: _cornerLabel(_activeHandle, imgRect),
                            rotationDegrees: _rotationDegrees,
                            flipHorizontal: _flipHorizontal,
                          ),
                        ),
                      if (_busy)
                        ColoredBox(
                          color: Colors.black.withValues(alpha: 0.5),
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            color: const Color(0xFF121622),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: _buildActiveControls(),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: const Color(0xFF121622),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _TabBtn(
                    icon: Icons.crop_rounded,
                    label: 'Crop',
                    active: _tab == _EditorTab.crop,
                    onTap: () => setState(() => _tab = _EditorTab.crop),
                  ),
                  _TabBtn(
                    icon: Icons.filter_b_and_w_rounded,
                    label: 'Filters',
                    active: _tab == _EditorTab.filters,
                    onTap: () => setState(() => _tab = _EditorTab.filters),
                  ),
                  _TabBtn(
                    icon: Icons.tune_rounded,
                    label: 'Adjust',
                    active: _tab == _EditorTab.adjust,
                    onTap: () => setState(() => _tab = _EditorTab.adjust),
                  ),
                  _TabBtn(
                    icon: Icons.text_fields_rounded,
                    label: 'Text',
                    active: _tab == _EditorTab.text,
                    onTap: () => setState(() => _tab = _EditorTab.text),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  NormalizedPoint _cornerNormalized(int index) => switch (index) {
    0 => _quad.topLeft,
    1 => _quad.topRight,
    2 => _quad.bottomRight,
    _ => _quad.bottomLeft,
  };

  String _cornerLabel(int index, Rect imgRect) {
    final p = _cornerNormalized(index);
    const names = <String>['TL', 'TR', 'BR', 'BL'];
    return '${names[index]} • ${(p.x * 100).round()}%, ${(p.y * 100).round()}%';
  }

  Widget _buildActiveControls() {
    switch (_tab) {
      case _EditorTab.crop:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _runAutoDetect,
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                    label: const Text('Auto Detect'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _selectFullImage,
                    icon: const Icon(Icons.crop_free_rounded, size: 18),
                    label: const Text('Full'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => setState(
                      () => _rotationDegrees = (_rotationDegrees - 90) % 360,
                    ),
                    icon: const Icon(Icons.rotate_left_rounded, size: 18),
                    label: const Text('Left'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => setState(
                      () => _rotationDegrees = (_rotationDegrees + 90) % 360,
                    ),
                    icon: const Icon(Icons.rotate_right_rounded, size: 18),
                    label: const Text('Right'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () =>
                        setState(() => _flipHorizontal = !_flipHorizontal),
                    icon: const Icon(Icons.flip_rounded, size: 18),
                    label: const Text('Flip'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children:
                    const <DetectionMode>[
                      DetectionMode.freeFormat,
                      DetectionMode.a4,
                      DetectionMode.a3,
                      DetectionMode.a5,
                      DetectionMode.letter,
                      DetectionMode.legal,
                    ].map((mode) {
                      final selected = _outputMode == mode;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            mode == DetectionMode.freeFormat
                                ? 'Free'
                                : mode.label,
                            style: TextStyle(
                              fontSize: 11,
                              color: selected ? Colors.white : Colors.white70,
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                          selected: selected,
                          selectedColor: AppColors.primaryContainer,
                          backgroundColor: const Color(0xFF1E2435),
                          side: BorderSide.none,
                          onSelected: (_) => setState(() => _outputMode = mode),
                        ),
                      );
                    }).toList(),
              ),
            ),
          ],
        );
      case _EditorTab.filters:
        return SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: EnhancementFilter.values.length,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final f = EnhancementFilter.values[index];
              final selected = _options.filter == f;
              return ChoiceChip(
                label: Text(f.label),
                selected: selected,
                selectedColor: AppColors.primaryContainer,
                backgroundColor: const Color(0xFF1E2435),
                labelStyle: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                ),
                side: BorderSide.none,
                onSelected: (_) =>
                    setState(() => _options = _options.copyWith(filter: f)),
              );
            },
          ),
        );
      case _EditorTab.adjust:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SliderRow(
              label: 'Bright',
              value: _options.brightness,
              onChanged: (v) =>
                  setState(() => _options = _options.copyWith(brightness: v)),
            ),
            _SliderRow(
              label: 'Contrast',
              value: _options.contrast,
              onChanged: (v) =>
                  setState(() => _options = _options.copyWith(contrast: v)),
            ),
            _SliderRow(
              label: 'Saturate',
              value: _options.saturation,
              onChanged: (v) =>
                  setState(() => _options = _options.copyWith(saturation: v)),
            ),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: const Text('Shadow Fix'),
                  selected: _options.shadowReduction,
                  onSelected: (v) => setState(
                    () => _options = _options.copyWith(shadowReduction: v),
                  ),
                ),
                FilterChip(
                  label: const Text('Whiten Page'),
                  selected: _options.backgroundWhitening,
                  onSelected: (v) => setState(
                    () => _options = _options.copyWith(backgroundWhitening: v),
                  ),
                ),
              ],
            ),
          ],
        );
      case _EditorTab.text:
        return Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _addTextNote,
                icon: const Icon(Icons.edit_note_rounded),
                label: Text(_annotationText == null ? 'Add Note' : 'Edit Note'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => OcrScreen(
                        documentTitle: widget.documentTitle,
                        page: widget.page,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.text_snippet_outlined),
                label: const Text('Extract Text'),
              ),
            ),
          ],
        );
    }
  }

  List<Offset> _cornerOffsets(Rect r) => <Offset>[
    Offset(
      r.left + _quad.topLeft.x * r.width,
      r.top + _quad.topLeft.y * r.height,
    ),
    Offset(
      r.left + _quad.topRight.x * r.width,
      r.top + _quad.topRight.y * r.height,
    ),
    Offset(
      r.left + _quad.bottomRight.x * r.width,
      r.top + _quad.bottomRight.y * r.height,
    ),
    Offset(
      r.left + _quad.bottomLeft.x * r.width,
      r.top + _quad.bottomLeft.y * r.height,
    ),
  ];

  ColorFilter _previewColorFilter() {
    final isGray =
        _options.filter == EnhancementFilter.grayscale ||
        _options.filter == EnhancementFilter.blackAndWhite ||
        _options.filter == EnhancementFilter.highContrast;
    final b =
        (_options.brightness * 45) +
        (_options.backgroundWhitening ? 16 : 0) +
        (_options.filter == EnhancementFilter.document ? 14 : 0) +
        (_options.filter == EnhancementFilter.whiteboard ? 22 : 0);
    final c =
        1.0 +
        _options.contrast * 0.45 +
        (_options.filter == EnhancementFilter.highContrast ? 0.5 : 0) +
        (_options.filter == EnhancementFilter.magicColor ? 0.25 : 0) +
        (_options.filter == EnhancementFilter.autoEnhance ? 0.16 : 0);

    if (isGray) {
      return ColorFilter.matrix(<double>[
        0.2126 * c,
        0.7152 * c,
        0.0722 * c,
        0,
        b,
        0.2126 * c,
        0.7152 * c,
        0.0722 * c,
        0,
        b,
        0.2126 * c,
        0.7152 * c,
        0.0722 * c,
        0,
        b,
        0,
        0,
        0,
        1,
        0,
      ]);
    }
    return ColorFilter.matrix(<double>[
      c,
      0,
      0,
      0,
      b,
      0,
      c,
      0,
      0,
      b,
      0,
      0,
      c,
      0,
      b,
      0,
      0,
      0,
      1,
      0,
    ]);
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Expanded(
          child: Slider(value: value, min: -1, max: 1, onChanged: onChanged),
        ),
      ],
    );
  }
}

class _TabBtn extends StatelessWidget {
  const _TabBtn({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.scanBeamTeal : Colors.white60;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: color, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _QuadOverlayPainter extends CustomPainter {
  const _QuadOverlayPainter({
    required this.quad,
    required this.imageRect,
    required this.activeIndex,
  });

  final DocumentQuad quad;
  final Rect imageRect;
  final int activeIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[
      Offset(
        imageRect.left + quad.topLeft.x * imageRect.width,
        imageRect.top + quad.topLeft.y * imageRect.height,
      ),
      Offset(
        imageRect.left + quad.topRight.x * imageRect.width,
        imageRect.top + quad.topRight.y * imageRect.height,
      ),
      Offset(
        imageRect.left + quad.bottomRight.x * imageRect.width,
        imageRect.top + quad.bottomRight.y * imageRect.height,
      ),
      Offset(
        imageRect.left + quad.bottomLeft.x * imageRect.width,
        imageRect.top + quad.bottomLeft.y * imageRect.height,
      ),
    ];

    final path = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.scanBeamTeal.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.scanBeamTeal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    for (var i = 0; i < pts.length; i++) {
      final isActive = i == activeIndex;
      canvas.drawCircle(
        pts[i],
        isActive ? 15 : 11,
        Paint()..color = isActive ? AppColors.primaryGlow : Colors.white,
      );
      canvas.drawCircle(
        pts[i],
        isActive ? 9 : 6,
        Paint()..color = AppColors.primaryContainer,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _QuadOverlayPainter old) =>
      old.quad != quad ||
      old.activeIndex != activeIndex ||
      old.imageRect != imageRect;
}

/// Real zoomed pixel loupe with crosshair displayed while dragging a corner.
class _CornerMagnifierLoupe extends StatelessWidget {
  const _CornerMagnifierLoupe({
    required this.imageFile,
    required this.imageRect,
    required this.cornerNormalized,
    required this.label,
    required this.rotationDegrees,
    required this.flipHorizontal,
  });

  final File imageFile;
  final Rect imageRect;
  final NormalizedPoint cornerNormalized;
  final String label;
  final int rotationDegrees;
  final bool flipHorizontal;

  @override
  Widget build(BuildContext context) {
    const double loupeSize = 96;
    const double zoom = 2.4;
    final dx =
        (loupeSize * 0.5) - (cornerNormalized.x * imageRect.width * zoom);
    final dy =
        (loupeSize * 0.5) - (cornerNormalized.y * imageRect.height * zoom);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: loupeSize,
          height: loupeSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0E1420),
            border: Border.all(color: AppColors.scanBeamTeal, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned(
                left: dx,
                top: dy,
                width: imageRect.width * zoom,
                height: imageRect.height * zoom,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(
                    flipHorizontal ? -1.0 : 1.0,
                    1.0,
                    1.0,
                  ),
                  child: RotatedBox(
                    quarterTurns: (rotationDegrees ~/ 90) % 4,
                    child: Image.file(imageFile, fit: BoxFit.fill),
                  ),
                ),
              ),
              Center(
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.primaryGlow,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
