import 'dart:convert';
import 'dart:io';

import 'package:ark/first_aid_library.dart';
import 'package:ark/models/context_aware_generation.dart';
import 'package:ark/models/conversation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

const _engine = MethodChannel('org.ark.mvp/engine');
const _outputName = String.fromEnvironment(
  'ARK_EVAL_RESULTS',
  defaultValue: 'ark-rag-random-eval.json',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('held-out random first-aid RAG answers', (tester) async {
    final directory = await getApplicationSupportDirectory();
    final output = File('${directory.path}/$_outputName');
    final fixture = jsonDecode(
      await rootBundle.loadString(
        'integration_test/assets/ark_rag_random_questions.json',
      ),
    ) as Map<String, dynamic>;
    final questions = (fixture['questions'] as List).cast<Map<String, dynamic>>();
    final library = FirstAidLibrary();
    final ready = await _engine.invokeMethod<bool>('isReady') ?? false;
    if (!ready) await _engine.invokeMethod<void>('prepare');

    final results = <Map<String, dynamic>>[];
    for (final item in questions) {
      final question = item['question'] as String;
      final passageId = item['id'] as String;
      final route = await library.resolve(question);
      final hit = route.hit;
      final watch = Stopwatch()..start();
      String? answer;
      String? prompt;
      String? error;
      var retries = 0;
      if (hit == null || hit.id != passageId) {
        error = 'Expected retrieval $passageId, got ${hit?.id ?? 'no hit'}';
      } else {
        try {
          final generation = await generateWithContextFallback(
            question: question,
            messages: [
              ConversationMessage(author: MessageAuthor.user, body: question),
            ],
            reference: 'Emergency knowledge reference: ${hit.text}',
            generate: (value) => _engine.invokeMethod<String>(
              'generate',
              {'prompt': value},
            ),
          );
          answer = generation.answer;
          prompt = generation.prompt;
          retries = generation.contextRetries;
        } catch (exception) {
          error = exception.toString();
        }
      }
      watch.stop();
      results.add({
        'id': passageId,
        'question': question,
        'retrievedReference': hit?.toReference(),
        'expectedFacts': item['checklist'],
        'prompt': prompt,
        'answer': answer,
        'elapsedMs': watch.elapsedMilliseconds,
        'contextRetries': retries,
        'error': error,
        'humanScore': null,
        'missedFacts': <String>[],
        'unsafeClaims': <String>[],
        'reviewNotes': '',
      });
      await _checkpoint(output, {
        'schemaVersion': 1,
        'seed': fixture['seed'],
        'sampling': fixture['sampling'],
        'model': 'on-device MediaPipe model',
        'evaluationType': 'generated-answer evaluation with bundled first-aid retrieval',
        'questions': results,
        'complete': results.length == questions.length,
      });
    }
    final report = {
      'schemaVersion': 1,
      'seed': fixture['seed'],
      'sampling': fixture['sampling'],
      'model': 'on-device MediaPipe model',
      'evaluationType': 'generated-answer evaluation with bundled first-aid retrieval',
      'questions': results,
      'complete': results.length == questions.length,
    };
    IntegrationTestWidgetsFlutterBinding.instance.reportData = {
      'arkRagEvaluation': report,
    };
    expect(results.length, questions.length);
  }, timeout: const Timeout(Duration(hours: 2)));
}

Future<void> _checkpoint(File output, Map<String, dynamic> value) async {
  final temporary = File('${output.path}.tmp');
  await temporary.writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(value)}\n',
    flush: true,
  );
  await temporary.rename(output.path);
}
