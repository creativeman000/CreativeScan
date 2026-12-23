/// Best-effort extracted fields from a receipt's offline OCR text.
/// Always show to the user for manual verification — never treat as guaranteed.
class ParsedReceipt {
  const ParsedReceipt({
    required this.merchant,
    required this.date,
    required this.totalAmount,
    required this.hasUncertainFields,
  });

  final String merchant;
  final String date;
  final String totalAmount;
  final bool hasUncertainFields;

  String toCsv() {
    String esc(String v) => '"${v.replaceAll('"', '""')}"';
    return 'Merchant,Date,Total\n${esc(merchant)},${esc(date)},${esc(totalAmount)}\n';
  }
}

/// Best-effort extracted fields from a business card's offline OCR text.
class ParsedBusinessCard {
  const ParsedBusinessCard({
    required this.name,
    required this.email,
    required this.phone,
    required this.company,
  });

  final String name;
  final String email;
  final String phone;
  final String company;
}

/// Offline heuristic parser for Receipts and Business Cards.
abstract final class StructuredFieldParser {
  static final RegExp _datePattern = RegExp(
    r'(\d{1,2}[\/\-\.]\d{1,2}[\/\-\.]\d{2,4}|\d{4}[\/\-]\d{1,2}[\/\-]\d{1,2})',
  );
  static final RegExp _totalLinePattern = RegExp(
    r'(total|amount|net|grand\s*total|payable)[^\d]{0,12}([\d,]+\.\d{2}|\d{1,6})',
    caseSensitive: false,
  );
  static final RegExp _emailPattern = RegExp(
    r'[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}',
  );
  static final RegExp _phonePattern = RegExp(r'(\+?\d[\d\s\-]{8,14}\d)');

  static ParsedReceipt parseReceipt(String ocrText) {
    final lines = ocrText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final merchant = lines.isEmpty ? '' : lines.first;
    final dateMatch = _datePattern.firstMatch(ocrText);
    final date = dateMatch?.group(0) ?? '';

    var total = '';
    for (final match in _totalLinePattern.allMatches(ocrText)) {
      total = match.group(2) ?? total;
    }

    return ParsedReceipt(
      merchant: merchant,
      date: date,
      totalAmount: total,
      hasUncertainFields: merchant.isEmpty || date.isEmpty || total.isEmpty,
    );
  }

  static ParsedBusinessCard parseBusinessCard(String ocrText) {
    final lines = ocrText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final email = _emailPattern.firstMatch(ocrText)?.group(0) ?? '';
    final phone = _phonePattern.firstMatch(ocrText)?.group(0)?.trim() ?? '';
    final name = lines.isNotEmpty ? lines.first : '';
    final company = lines.length > 1 ? lines[1] : '';

    return ParsedBusinessCard(
      name: name,
      email: email,
      phone: phone,
      company: company,
    );
  }
}
