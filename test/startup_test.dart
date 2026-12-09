import 'dart:async';
import 'dart:convert';

import 'package:ark/main.dart';
import 'package:ark/models/conversation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const engineChannel = MethodChannel('org.ark.mvp/engine');
  const statusChannel = EventChannel('org.ark.mvp/engine/status');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  setUp(() {
    messenger.setMockStreamHandler(
      statusChannel,
      MockStreamHandler.inline(onListen: (_, events) => events.success('idle')),
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(engineChannel, null);
    messenger.setMockStreamHandler(statusChannel, null);
  });

  testWidgets(
    'startup waits for the offline model before showing restored chat',
    (tester) async {
      final interrupted = Completer<void>();
      final prepared = Completer<void>();
      var preparationCount = 0;
      const savedMessage = 'A saved question';
      SharedPreferences.setMockInitialValues({
        'ark.setup': true,
        'ark.threads': jsonEncode([
          ConversationThread(
            id: 'saved',
            title: savedMessage,
            messages: const [
              ConversationMessage(
                author: MessageAuthor.user,
                body: savedMessage,
              ),
            ],
          ).toJson(),
        ]),
      });
      messenger.setMockMethodCallHandler(engineChannel, (call) async {
        if (call.method == 'isReady') return true;
        if (call.method == 'prepare') {
          preparationCount++;
          if (preparationCount == 1) {
            await interrupted.future;
            throw PlatformException(code: 'inference_failed');
          }
          await prepared.future;
        }
        return null;
      });

      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );

      await tester.pumpWidget(const ArkApp());
      await _pumpUntilVisible(
        tester,
        find.text('Preparing the offline model…'),
      );
      expect(find.text(savedMessage), findsNothing);
      expect(
        tester
            .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .map((indicator) => indicator.value),
        [1.0, 1.0, null],
      );

      tester.view.physicalSize = const Size(640, 320);
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      await tester.pump();
      expect(
        find.text('Archived Resources & Knowledge').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      expect(preparationCount, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      interrupted.complete();
      await tester.pump();
      expect(find.text(savedMessage), findsNothing);
      expect(preparationCount, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(preparationCount, 2);
      expect(find.text(savedMessage), findsNothing);

      prepared.complete();
      await _pumpUntilVisible(tester, find.text(savedMessage));
      expect(find.text('Archived Resources & Knowledge'), findsNothing);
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
