import 'package:flutter/material.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/constants/app_constants.dart';

/// Branded logo widget backed by the generated Creative Scan launcher artwork
/// with a vector fallback if assets cannot load in unit tests.
class CreativeScanLogo extends StatelessWidget {
  const CreativeScanLogo({this.size = 40, this.borderRadius, super.key});

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? size * 0.24;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        AppConstants.logoAssetPath,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primary, AppColors.primaryContainer],
            ),
          ),
          child: Icon(
            Icons.document_scanner_rounded,
            size: size * 0.54,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
