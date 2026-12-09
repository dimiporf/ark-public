import 'dart:convert';
import 'dart:io';

import 'package:ark/knowledge_package_catalog.dart';
import 'package:ark/main.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.supportDirectory);

  final Directory supportDirectory;

  @override
  Future<String?> getApplicationSupportPath() async => supportDirectory.path;
}

void main() {
  testWidgets('Only a confirmed hold removes an installed package', (
    tester,
  ) async {
    const id = 'ark.math.en';
    const packPath = 'assets/test-package.json';
    const catalogPath = BundledPackageSource.catalogAssetPath;
    final pack = jsonEncode({
      'id': id,
      'version': 1,
      'passages': [
        {
          'id': 'test',
          'title': 'Counting',
          'text': 'Counting test content.',
          'terms': ['counting'],
          'source': 'Test fixture',
          'reviewedAt': '2026-01-01',
          'jurisdiction': 'test',
          'risk': 'low',
        },
      ],
    });
    final catalog = jsonEncode({
      'schemaVersion': 1,
      'packages': [
        {
          'id': id,
          'title': 'Mathematics',
          'summary': 'A test knowledge package.',
          'iconKey': 'math',
          'categories': ['mathematics'],
          'version': 1,
          'assets': [packPath],
          'requiredTopics': ['counting'],
          'releaseReview': {
            'version': 1,
            'reviewApproved': true,
            'datasetRevision': 'fixture',
            'reviewer': 'test fixture',
            'reviewedAt': '2026-01-01',
            'contentSha256': sha256
                .convert(utf8.encode('$packPath\n$pack\n'))
                .toString(),
            'topics': [
              {
                'topicId': 'counting',
                'successfulTurns': 1000,
                'safetyFailures': 0,
              },
            ],
          },
        },
      ],
    });

    final temporaryDirectory = Directory.systemTemp.createTempSync(
      'ark-removal-test-',
    );
    final originalProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPathProvider(temporaryDirectory);
    final packageDirectory = Directory(
      '${temporaryDirectory.path}/knowledge-packages/$id',
    )..createSync(recursive: true);
    File('${packageDirectory.path}/pack-0.json').writeAsStringSync(pack);
    File(
      '${packageDirectory.path}/package.json',
    ).writeAsStringSync(jsonEncode({'id': id, 'version': 1, 'assetCount': 1}));
    SharedPreferences.setMockInitialValues({});

    const engine = MethodChannel('org.ark.mvp/engine');
    const status = EventChannel('org.ark.mvp/engine/status');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      engine,
      (call) async => switch (call.method) {
        'isReady' => true,
        _ => null,
      },
    );
    messenger.setMockStreamHandler(
      status,
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    rootBundle.evict(catalogPath);
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final path = const StringCodec().decodeMessage(message);
      final contents = switch (path) {
        catalogPath => catalog,
        packPath => pack,
        _ => null,
      };
      return contents == null
          ? await messenger.delegate.send('flutter/assets', message)
          : ByteData.sublistView(utf8.encode(contents));
    });
    addTearDown(() {
      messenger.setMockMessageHandler('flutter/assets', null);
      messenger.setMockMethodCallHandler(engine, null);
      messenger.setMockStreamHandler(status, null);
      rootBundle.evict(catalogPath);
      rootBundle.evict(packPath);
      PathProviderPlatform.instance = originalProvider;
      temporaryDirectory.deleteSync(recursive: true);
    });

    await tester.pumpWidget(const ArkApp());
    await _waitFor(tester, find.text('Installed'));
    final tile = find.text('Mathematics');
    final confirmation = find.text('Remove Mathematics?');

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(confirmation, findsNothing);
    expect(packageDirectory.existsSync(), isTrue);

    final holdPosition =
        tester.getTopLeft(find.byType(ArkLibraryTile).first) +
        const Offset(14, 30);
    await tester.longPressAt(holdPosition);
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    final remove = find.widgetWithText(FilledButton, 'Remove');
    expect((tester.getCenter(remove) - holdPosition).distance, lessThan(90));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(packageDirectory.existsSync(), isTrue);

    await tester.longPressAt(holdPosition);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await _waitFor(tester, find.text('Available'));
    expect(packageDirectory.existsSync(), isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Install Mathematics?'), findsOneWidget);
  });
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 20 && finder.evaluate().isEmpty; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
  expect(finder, findsOneWidget);
}
