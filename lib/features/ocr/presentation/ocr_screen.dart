import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/widgets/status_badge.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/features/ocr/data/ocr_engine.dart';
import 'package:creative_scan/features/tools/data/structured_field_parser.dart';

/// On-device OCR extraction screen supporting English, Hindi, and Marathi.
class OcrScreen extends ConsumerStatefulWidget {
  const OcrScreen({required this.documentTitle, required this.page, super.key});

  final String documentTitle;
  final DocumentPageRecord page;

  @override
  ConsumerState<OcrScreen> createState() => _OcrScreenState();
}

class _OcrScreenState extends ConsumerState<OcrScreen> {
  late final TextEditingController _textController;
  OcrLanguage _language = OcrLanguage.english;
  bool _running = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(
      text: widget.page.extractedOcrText ?? '',
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _runOcr() async {
    setState(() {
      _running = true;
      _message = null;
    });
    try {
      final result = await const MlKitOnDeviceOcrEngine().recognizePage(
        imagePath: widget.page.displayImagePath,
        pageIndex: widget.page.pageIndex,
        language: _language,
      );
      if (!mounted) return;
      _textController.text = result.text;
      await ref
          .read(documentRepositoryProvider)
          .updatePageOcrText(widget.page.id, result.text);
      setState(() {
        _message = result.text.trim().isEmpty
            ? 'No printed text was detected on this page.'
            : 'Text extracted offline and saved locally.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'Could not read text on this page. Try a clearer scan.';
      });
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _saveText() async {
    await ref
        .read(documentRepositoryProvider)
        .updatePageOcrText(widget.page.id, _textController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Extracted text saved locally.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Extract Text'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.md),
            child: StatusBadge(
              label: 'Offline OCR',
              icon: Icons.memory_rounded,
              tone: StatusBadgeTone.privacy,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: OcrLanguage.values.map((lang) {
                return ChoiceChip(
                  label: Text(lang.label),
                  selected: _language == lang,
                  onSelected: (_) => setState(() => _language = lang),
                );
              }).toList(),
            ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _running ? null : _runOcr,
                icon: _running
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.document_scanner_outlined),
                label: Text(
                  _running ? 'Reading text on device...' : 'Run On-Device OCR',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Runs privately on your phone. Handwriting accuracy may vary.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_message != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                _message!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _textController,
              maxLines: 14,
              decoration: const InputDecoration(
                hintText: 'Extracted text will appear here for editing...',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _textController.text.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(
                              ClipboardData(text: _textController.text),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied to clipboard.'),
                              ),
                            );
                          },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saveText,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save'),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                IconButton.outlined(
                  tooltip: 'Share text',
                  onPressed: _textController.text.isEmpty
                      ? null
                      : () => SharePlus.instance.share(
                          ShareParams(
                            title: widget.documentTitle,
                            text: _textController.text,
                          ),
                        ),
                  icon: const Icon(Icons.share_outlined),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _textController.text.trim().isEmpty
                      ? null
                      : () {
                          final parsed = StructuredFieldParser.parseReceipt(
                            _textController.text,
                          );
                          showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Parsed Receipt (Verify)'),
                              content: Text(
                                'Merchant: ${parsed.merchant}\n'
                                'Date: ${parsed.date}\n'
                                'Total: ${parsed.totalAmount}\n\n'
                                '${parsed.hasUncertainFields ? "Some fields look uncertain. Please verify manually." : "Review before exporting."}',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.pop(context);
                                    SharePlus.instance.share(
                                      ShareParams(
                                        title: '${widget.documentTitle}.csv',
                                        text: parsed.toCsv(),
                                      ),
                                    );
                                  },
                                  child: const Text('Share CSV'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('OK'),
                                ),
                              ],
                            ),
                          );
                        },
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Parse Receipt'),
                ),
                OutlinedButton.icon(
                  onPressed: _textController.text.trim().isEmpty
                      ? null
                      : () {
                          final card = StructuredFieldParser.parseBusinessCard(
                            _textController.text,
                          );
                          showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Parsed Contact (Verify)'),
                              content: Text(
                                'Name: ${card.name}\n'
                                'Company: ${card.company}\n'
                                'Email: ${card.email}\n'
                                'Phone: ${card.phone}',
                              ),
                              actions: [
                                FilledButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('OK'),
                                ),
                              ],
                            ),
                          );
                        },
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Parse Card'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
