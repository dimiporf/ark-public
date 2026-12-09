import 'package:ark/main.dart';
import 'package:ark/models/conversation.dart';
import 'package:ark/widgets/clinical_review_warning.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Test-only adapter for path_provider's platform interface.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPathProvider extends PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => '/tmp/ark-test';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const engineChannel = MethodChannel('org.ark.mvp/engine');
  const statusChannel = EventChannel('org.ark.mvp/engine/status');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late PathProviderPlatform originalPathProvider;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPathProvider();
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') {
        return '/tmp/ark-test';
      }
      return null;
    });
    messenger.setMockMethodCallHandler(engineChannel, (call) async {
      if (call.method == 'isReady') return false;
      return null;
    });
    messenger.setMockStreamHandler(
      statusChannel,
      MockStreamHandler.inline(
        onListen: (_, events) {
          events.success('idle');
        },
      ),
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(engineChannel, null);
    messenger.setMockStreamHandler(statusChannel, null);
    PathProviderPlatform.instance = originalPathProvider;
  });

  testWidgets(
    'startup shows the library and Android Back returns to the previous screen',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ArkApp());
      expect(find.text('Archived Resources & Knowledge'), findsOneWidget);
      await _pumpUntilVisible(tester, find.text('Open chat'));
      expect(find.text('Archived Resources & Knowledge'), findsNothing);
      for (final title in const [
        'Mathematics',
        'First aid',
        'Water & sanitation',
        'Food & cooking',
        'Food growing',
        'Shelter',
        'Fire & energy',
        'Tools & repairs',
        'Navigation',
        'Communications',
      ]) {
        expect(find.text(title), findsOneWidget);
      }

      expect(find.text('Open chat'), findsOneWidget);
      expect(find.text('ARK'), findsOneWidget);
      final mathematicsTile = find.byType(ArkLibraryTile).at(0);
      expect(
        find.descendant(of: mathematicsTile, matching: find.text('Soon')),
        findsOneWidget,
      );
      final firstAidTile = find.byType(ArkLibraryTile).at(1);
      expect(
        find.descendant(of: firstAidTile, matching: find.text('Soon')),
        findsOneWidget,
      );

      tester.view.physicalSize = const Size(800, 360);
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Five tiles share the first row, and the next tile starts a second row.
      final firstTile = tester.getCenter(find.byType(ArkLibraryTile).at(0));
      final fifthTile = tester.getCenter(find.byType(ArkLibraryTile).at(4));
      final sixthTile = tester.getCenter(find.byType(ArkLibraryTile).at(5));
      expect(fifthTile.dy, firstTile.dy);
      expect(sixthTile.dy, greaterThan(firstTile.dy));
      expect(find.text('Open chat'), findsOneWidget);
      for (final title in const [
        'Mathematics',
        'First aid',
        'Water & sanitation',
        'Food & cooking',
        'Food growing',
        'Shelter',
        'Fire & energy',
        'Tools & repairs',
        'Navigation',
        'Communications',
      ]) {
        expect(find.text(title), findsOneWidget);
      }

      tester.view.physicalSize = const Size(800, 600);
      await tester.pump();
      // Open chat without installing any available knowledge package.
      await tester.tap(find.text('Open chat'));
      await _pumpUntilVisible(tester, find.byTooltip('Library'));
      expect(find.text('Ask ARK'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Open chat'), findsOneWidget);

      await tester.tap(find.text('Open chat'));
      await _pumpUntilVisible(tester, find.byTooltip('Library'));
      await tester.tap(find.byTooltip('Library'));
      await tester.pump();
      expect(find.text('Open chat'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Ask ARK'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('clinical-review warning displays clear demo guidance', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ClinicalReviewWarning())),
    );

    expect(find.text('DEMO · NOT CLINICALLY REVIEWED'), findsOneWidget);
    expect(
      find.textContaining(
        'not a diagnosis or a substitute for professional care',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Do not delay care to use ARK.'),
      findsOneWidget,
    );
  });

  testWidgets('thinking indicator switches from dim to illuminated', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: ArkThinkingIndicator(isThinking: false)),
        ),
      ),
    );
    expect(find.byTooltip('ARK is idle'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: ArkThinkingIndicator(isThinking: true)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byTooltip('ARK is thinking'), findsOneWidget);
    final indicator = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('ark-thinking-indicator')),
    );
    expect((indicator.decoration! as BoxDecoration).boxShadow, isNotEmpty);
  });

  testWidgets('library tiles use a faded icon behind a readable label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              height: 130,
              child: ArkLibraryTile(
                title: 'Water & sanitation',
                icon: Icons.water_drop_outlined,
                compact: false,
                installed: false,
                available: true,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Water & sanitation'), findsOneWidget);
    expect(find.text('Available'), findsOneWidget);
    expect(find.byIcon(Icons.water_drop_outlined), findsOneWidget);
    expect(
      find
          .ancestor(
            of: find.byIcon(Icons.water_drop_outlined),
            matching: find.byType(Center),
          )
          .first,
      findsOneWidget,
    );
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, lessThan(0.2));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              height: 130,
              child: ArkLibraryTile(
                title: 'Water & sanitation',
                icon: Icons.water_drop_outlined,
                compact: false,
                available: true,
                installed: true,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Installed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, brightness) in [
    (const Size(390, 844), Brightness.light),
    (const Size(390, 844), Brightness.dark),
    (const Size(844, 390), Brightness.light),
    (const Size(844, 390), Brightness.dark),
  ]) {
    testWidgets('Recent deletion uses an anchored hold in $size $brightness', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = ThemeData(brightness: brightness);
      Object? selection;
      final history = [
        ConversationThread(
          id: 'recent-1',
          title: 'Recent thread',
          messages: const [
            ConversationMessage(author: MessageAuthor.user, body: 'Question'),
          ],
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () async {
                    selection = await showModalBottomSheet<Object>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => RecentConversationSheet(history: history),
                    );
                  },
                  child: const Text('Open Recent'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Recent'));
      await tester.pumpAndSettle();
      final row = find.text('Recent thread');
      await tester.drag(row, const Offset(-110, 0));
      await tester.pumpAndSettle();
      expect(find.text('Delete conversation?'), findsNothing);

      final position = tester.getCenter(row);
      await tester.longPressAt(position);
      await tester.pumpAndSettle();
      expect(find.text('Delete conversation?'), findsOneWidget);
      final delete = find.widgetWithText(FilledButton, 'Delete');
      expect(delete.hitTestable(), findsOneWidget);
      expect((tester.getCenter(delete) - position).distance, lessThan(90));
      final button = tester.widget<FilledButton>(delete);
      expect(
        button.style!.backgroundColor!.resolve({}),
        theme.colorScheme.error,
      );
      expect(
        button.style!.foregroundColor!.resolve({}),
        theme.colorScheme.onError,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      expect(selection, isNull);

      await tester.longPressAt(position);
      await tester.pumpAndSettle();
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(selection, isNotNull);
    });
  }

  testWidgets(
    'Send control stays visible in narrow portrait and landscape chat',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ArkChatComposer(
                  controller: controller,
                  enabled: true,
                  onSend: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byTooltip('Send'), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(800, 360);
      await tester.pump();
      expect(find.byTooltip('Send'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  expect(finder, findsOneWidget);
}
