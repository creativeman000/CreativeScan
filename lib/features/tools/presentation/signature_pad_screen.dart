import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/data/database/database_providers.dart';

/// Interactive visual signature pad (finger or stylus) saved locally as PNG.
///
/// Clearly distinguishes a visual signature image from a legally validated
/// cryptographic digital signature.
class SignaturePadScreen extends ConsumerStatefulWidget {
  const SignaturePadScreen({super.key});

  @override
  ConsumerState<SignaturePadScreen> createState() => _SignaturePadScreenState();
}

class _SignaturePadScreenState extends ConsumerState<SignaturePadScreen> {
  final List<List<Offset>> _strokes = <List<Offset>>[];
  List<Offset>? _activeStroke;
  bool _saving = false;

  Future<void> _saveSignature() async {
    if (_strokes.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final paint = Paint()
        ..color = Colors.black
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      for (final stroke in _strokes) {
        if (stroke.length < 2) continue;
        final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
        for (var i = 1; i < stroke.length; i++) {
          path.lineTo(stroke[i].dx, stroke[i].dy);
        }
        canvas.drawPath(path, paint);
      }

      final picture = recorder.endRecording();
      final image = await picture.toImage(600, 260);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final docsDir = await ref
          .read(privateStorageServiceProvider)
          .documentsDirectory();
      final file = File(
        '${docsDir.path}${Platform.pathSeparator}signature_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Visual signature saved privately on your phone.'),
        ),
      );
      Navigator.of(context).pop(file.path);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Signature Pad'),
        actions: [
          TextButton(
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.clear()),
            child: const Text('Clear'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            children: [
              const Text(
                'Draw your signature below. Visual signatures are images for '
                'convenience and are not legally certified digital signatures.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: AppSpacing.md),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: GestureDetector(
                    onPanStart: (d) {
                      final stroke = <Offset>[d.localPosition];
                      setState(() {
                        _activeStroke = stroke;
                        _strokes.add(stroke);
                      });
                    },
                    onPanUpdate: (d) {
                      setState(() => _activeStroke?.add(d.localPosition));
                    },
                    onPanEnd: (_) => _activeStroke = null,
                    child: CustomPaint(
                      painter: _SignaturePainter(strokes: _strokes),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _strokes.isEmpty || _saving
                      ? null
                      : _saveSignature,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving...' : 'Save Signature Locally'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  const _SignaturePainter({required this.strokes});
  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter old) => true;
}
