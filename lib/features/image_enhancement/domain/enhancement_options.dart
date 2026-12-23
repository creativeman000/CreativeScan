/// Scan capture mode selector shown in the Scanner UI.
enum ScanMode {
  document('Document'),
  receipt('Receipt'),
  idCard('ID Card'),
  whiteboard('Whiteboard');

  const ScanMode(this.label);
  final String label;
}

/// All 8 required on-device enhancement filters.
enum EnhancementFilter {
  original('Original'),
  autoEnhance('Auto Enhance'),
  magicColor('Magic Color'),
  blackAndWhite('B&W'),
  grayscale('Grayscale'),
  highContrast('High Contrast'),
  document('Document'),
  whiteboard('Whiteboard');

  const EnhancementFilter(this.label);
  final String label;
}

/// Manual adjustment parameters applied on top of a filter preset.
/// Ranges are normalized around neutral defaults (`0.0`).
class EnhancementOptions {
  const EnhancementOptions({
    this.filter = EnhancementFilter.original,
    this.brightness = 0.0,
    this.contrast = 0.0,
    this.saturation = 0.0,
    this.sharpness = 0.0,
    this.exposure = 0.0,
    this.shadowReduction = false,
    this.backgroundWhitening = false,
    this.noiseReduction = false,
  });

  final EnhancementFilter filter;
  final double brightness; // -1.0 .. 1.0
  final double contrast; // -1.0 .. 1.0
  final double saturation; // -1.0 .. 1.0
  final double sharpness; //  0.0 .. 1.0
  final double exposure; // -1.0 .. 1.0
  final bool shadowReduction;
  final bool backgroundWhitening;
  final bool noiseReduction;

  EnhancementOptions copyWith({
    EnhancementFilter? filter,
    double? brightness,
    double? contrast,
    double? saturation,
    double? sharpness,
    double? exposure,
    bool? shadowReduction,
    bool? backgroundWhitening,
    bool? noiseReduction,
  }) {
    return EnhancementOptions(
      filter: filter ?? this.filter,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      sharpness: sharpness ?? this.sharpness,
      exposure: exposure ?? this.exposure,
      shadowReduction: shadowReduction ?? this.shadowReduction,
      backgroundWhitening: backgroundWhitening ?? this.backgroundWhitening,
      noiseReduction: noiseReduction ?? this.noiseReduction,
    );
  }
}

/// Normalized `[0.0 .. 1.0]` corner coordinate for document cropping.
class NormalizedPoint {
  const NormalizedPoint(this.x, this.y);
  final double x;
  final double y;
}

/// Four-corner document boundary polygon (topLeft, topRight, bottomRight, bottomLeft).
class DocumentQuad {
  const DocumentQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  static const DocumentQuad fullFrame = DocumentQuad(
    topLeft: NormalizedPoint(0.05, 0.05),
    topRight: NormalizedPoint(0.95, 0.05),
    bottomRight: NormalizedPoint(0.95, 0.95),
    bottomLeft: NormalizedPoint(0.05, 0.95),
  );

  final NormalizedPoint topLeft;
  final NormalizedPoint topRight;
  final NormalizedPoint bottomRight;
  final NormalizedPoint bottomLeft;
}
