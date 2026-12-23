import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/app/app.dart';
import 'package:creative_scan/app/theme/theme_controller.dart';
import 'package:creative_scan/core/services/private_storage_service.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/folder_record.dart';

class _FakeStorageService implements PrivateStorageService {
  @override
  Future<StorageUsage> calculateUsage() async => StorageUsage.empty;

  @override
  Future<int> clearTemporaryFiles() async => 0;

  @override
  Future<Directory> documentsDirectory() => throw UnimplementedError();

  @override
  Future<Directory> tempProcessingDirectory() => throw UnimplementedError();

  @override
  Future<Directory> thumbnailsDirectory() => throw UnimplementedError();
}

Widget _buildTestApp({
  List<DocumentRecord> documents = const <DocumentRecord>[],
}) {
  return ProviderScope(
    overrides: [
      recentDocumentsProvider.overrideWith(
        (ref) => Stream<List<DocumentRecord>>.value(documents),
      ),
      allDocumentsProvider.overrideWith(
        (ref) => Stream<List<DocumentRecord>>.value(documents),
      ),
      foldersProvider.overrideWith(
        (ref) => Stream<List<FolderRecord>>.value(const <FolderRecord>[]),
      ),
      privateStorageServiceProvider.overrideWithValue(_FakeStorageService()),
    ],
    child: const CreativeScanApp(),
  );
}

void main() {
  testWidgets('renders Home with offline-first empty state and privacy badge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    expect(find.text('Creative Scan'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Cloud backup off'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('No documents yet'), 200);
    expect(find.text('No documents yet'), findsOneWidget);
  });

  testWidgets('navigates across all five primary destinations', (tester) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text('Your local library is empty'), findsOneWidget);

    await tester.tap(find.text('Scan'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Gallery'), findsOneWidget);

    await tester.tap(find.text('Tools'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('PDF Toolkit'), findsOneWidget);
    expect(find.text('Visual Signature Pad'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('AMOLED Black'), findsOneWidget);
  });

  testWidgets('switches theme preference to AMOLED Black in Settings', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        recentDocumentsProvider.overrideWith(
          (ref) => Stream<List<DocumentRecord>>.value(const <DocumentRecord>[]),
        ),
        allDocumentsProvider.overrideWith(
          (ref) => Stream<List<DocumentRecord>>.value(const <DocumentRecord>[]),
        ),
        foldersProvider.overrideWith(
          (ref) => Stream<List<FolderRecord>>.value(const <FolderRecord>[]),
        ),
        privateStorageServiceProvider.overrideWithValue(_FakeStorageService()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const CreativeScanApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AMOLED Black'));
    await tester.pumpAndSettle();

    expect(container.read(themePreferenceProvider), AppThemePreference.amoled);
  });

  testWidgets('uses NavigationRail on tablet width viewports', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
