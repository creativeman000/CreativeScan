import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:creative_scan/app/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Tune the decoded image cache for smooth scrolling without GC spikes or OOM
  // pressure on budget Android devices (3-6 GB RAM) and tablets alike.
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = 80;
  imageCache.maximumSizeBytes = 36 << 20; // 36 MiB cap

  // Strictly offline-first: zero cloud requests, ads, analytics, or remote SDK
  // initialization before explicit user consent.
  runApp(const ProviderScope(child: CreativeScanApp()));
}
