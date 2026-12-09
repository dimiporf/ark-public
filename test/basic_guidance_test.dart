import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/first_aid_library.dart';
import '../lib/models/emergency_answer_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cases = jsonDecode(
    File('integration_test/assets/basic_guidance_chains.json')
        .readAsStringSync(),
  ) as List;

  test(
    'A new water question takes precedence over first aid history',
    () async {
      SharedPreferences.setMockInitialValues({});
      const library = FirstAidLibrary(includeBasicDemo: true);
      final route = await library.resolve(
        'Where can I find water nearby?',
        followsFirstAid: true,
        context: 'User: How do I stop severe bleeding?\nARK: Apply pressure.',
      );
      expect(route.hit?.id, FirstAidLibrary.nearbyWaterPassageId);
      expect(route.moduleId, FirstAidLibrary.emergencyModuleId);
      final answer = const EmergencyAnswerGuard().review(
        '',
        route.hit!,
        question: 'Where can I find water nearby?',
      );
      expect(answer.answer, contains('does not know'));
      expect(answer.answer, contains('before drinking'));
    },
  );

  for (final row in cases.cast<List>()) {
    final [id, initial, followUp] = row.cast<String>();
    test('Offline simulation: $id', () async {
      SharedPreferences.setMockInitialValues({});
      const library = FirstAidLibrary(includeBasicDemo: true);
      const guard = EmergencyAnswerGuard();
      var context = '';
      for (final question in [initial, followUp]) {
        final route = await library.resolve(
          question,
          followsFirstAid: context.isNotEmpty,
          context: context,
        );
        expect(route.hit?.id, id, reason: question);
        final hit = route.hit!;
        expect(Uri.parse(hit.url).scheme, 'https');
        final answer = guard.review('', hit, question: question);
        expect(answer.usedReferenceFallback, isTrue);
        expect(
          answer.answer,
          isNot(contains('does not cover that detail')),
          reason: question,
        );
        context += 'User: $question\nARK: ${answer.answer}\n';
      }
    });
  }
}
