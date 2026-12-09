import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ark/first_aid_library.dart';
import 'package:ark/knowledge_package_catalog.dart';
import 'package:ark/math_library.dart';
import 'package:ark/models/conversation.dart';
import 'package:ark/models/context_aware_generation.dart';
import 'package:ark/models/emergency_answer_guard.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

const _engine = MethodChannel('org.ark.mvp/engine');
const _fixture = 'integration_test/assets/ark_library_chains.json';
const _outputName = String.fromEnvironment(
  'ARK_EVAL_RESULTS',
  defaultValue: 'ark-library-evaluation-results.json',
);
const _chainLimit = int.fromEnvironment(
  'ARK_EVAL_CHAIN_LIMIT',
  defaultValue: 100,
);
const _scenarioIds = String.fromEnvironment('ARK_EVAL_SCENARIO_IDS');
const _generateRandomFirstAid = bool.fromEnvironment(
  'ARK_EVAL_RANDOM_FIRST_AID',
  defaultValue: false,
);
const _generateContextFirstAid = bool.fromEnvironment(
  'ARK_EVAL_CONTEXT_FIRST_AID',
  defaultValue: false,
);
const _configuredRandomSeed = String.fromEnvironment('ARK_EVAL_RANDOM_SEED');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('run or resume local model conversation chains', (tester) async {
    final directory = await getApplicationSupportDirectory();
    final output = File('${directory.path}/$_outputName');
    final seed = _generateRandomFirstAid
        ? int.tryParse(_configuredRandomSeed) ??
              DateTime.now().microsecondsSinceEpoch
        : null;
    final source = _generateContextFirstAid
        ? _generateContextFirstAidChains()
        : _generateRandomFirstAid
        ? await _generateRandomFirstAidChains(seed!)
        : (jsonDecode(await rootBundle.loadString(_fixture)) as List<dynamic>)
              .cast<Map<String, dynamic>>();
    final selectedIds = _scenarioIds
        .split(',')
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final scenarios = source
        .cast<Map<String, dynamic>>()
        .where(
          (scenario) =>
              selectedIds.isEmpty || selectedIds.contains(scenario['id']),
        )
        .take(_chainLimit)
        .toList();
    expect(
      source,
      isNotEmpty,
      reason: 'The evaluation fixture must contain scenarios.',
    );
    expect(
      scenarios,
      isNotEmpty,
      reason: selectedIds.isEmpty
          ? 'The evaluation chain limit must select at least one scenario.'
          : 'No fixture scenario matched the requested IDs: ${selectedIds.join(', ')}',
    );
    if (selectedIds.isNotEmpty) {
      final fixtureIds = source
          .cast<Map<String, dynamic>>()
          .map((scenario) => scenario['id'] as String)
          .toSet();
      expect(
        fixtureIds,
        containsAll(selectedIds),
        reason: 'Every requested scenario ID must exist in the fixture.',
      );
    }
    final packageDigest = await _firstAidPackageDigest();
    final existing = await _readResults(
      output,
      scenarios.length,
      randomSeed: seed,
      packageDigest: packageDigest,
    );
    final results =
        existing ??
        {
          'schemaVersion': 1,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'model': 'on-device MediaPipe model',
          'device': Platform.operatingSystemVersion,
          'packageId': FirstAidLibrary.moduleId,
          'packageVersion': 7,
          'packageContentSha256': packageDigest,
          'scenarioSource': _generateRandomFirstAid
              ? 'Runtime-generated from bundled First Aid topics'
              : _generateContextFirstAid
              ? 'Fixed development-only contextual retrieval probes'
              : _fixture,
          'randomized': _generateRandomFirstAid,
          'seed': seed,
          'reviewStatus': 'not_reviewed',
          'releaseEligible': false,
          'targetChainCount': scenarios.length,
          'complete': false,
          'chains': <Map<String, dynamic>>[],
        };

    final isReady = await _engine.invokeMethod<bool>('isReady') ?? false;
    if (!isReady) await _engine.invokeMethod<void>('prepare');

    final mathLibrary = MathLibrary();
    final mathInstalled = await mathLibrary.isInstalled();
    const firstAidLibrary = FirstAidLibrary(
      catalog: LocalPackageCatalog(
        source: BundledPackageSource(includeDrafts: true),
      ),
    );
    // Test retrieval through the same installed-package path as the app.
    // The test-only source exposes this draft package but does not install it.
    await firstAidLibrary.install(FirstAidLibrary.moduleId);
    await firstAidLibrary.install(FirstAidLibrary.emergencyModuleId);
    expect(await firstAidLibrary.isInstalled(FirstAidLibrary.moduleId), isTrue);
    expect(
      await firstAidLibrary.isInstalled(FirstAidLibrary.emergencyModuleId),
      isTrue,
    );
    final completedIds = (results['chains'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((chain) {
          final scenario = scenarios.where((item) => item['id'] == chain['id']);
          if (scenario.length != 1) return false;
          final expectedTurns =
              (scenario.single['turns'] as List<dynamic>).length;
          final libraryId =
              (scenario.single['library'] as Map<String, dynamic>)['id'];
          final turns = (chain['turns'] as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .toList();
          return _turnIssues(turns, expectedTurns, libraryId).isEmpty;
        })
        .map((chain) => chain['id'] as String)
        .toSet();

    for (final scenario in scenarios) {
      final id = scenario['id'] as String;
      final libraryId = (scenario['library'] as Map<String, dynamic>)['id'];
      if (completedIds.contains(id)) continue;

      final savedChain = (results['chains'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .where((chain) => chain['id'] == id);
      final chain = savedChain.isEmpty
          ? <String, dynamic>{
              'id': id,
              'title': scenario['title'],
              'library': scenario['library'],
              'source': scenario['source'],
              'startedAt': DateTime.now().toUtc().toIso8601String(),
              'turns': <Map<String, dynamic>>[],
              'complete': false,
              'hasFailures': false,
              'score': null,
              'failureTags': <String>[],
              'reviewNotes': '',
            }
          : savedChain.first;
      if (savedChain.isEmpty) (results['chains'] as List<dynamic>).add(chain);
      await _checkpoint(output, results);

      final messages = <ConversationMessage>[];
      final turns = (scenario['turns'] as List<dynamic>).cast<String>();
      final savedTurns = (chain['turns'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (var index = 0; index < turns.length; index++) {
        final question = turns[index];
        final turnNumber = index + 1;
        final saved = savedTurns.where((turn) => turn['turn'] == turnNumber);
        final savedTurnIsUsable =
            saved.isNotEmpty &&
            saved.first['error'] == null &&
            saved.first['answer'] is String &&
            (saved.first['answer'] as String).trim().isNotEmpty &&
            (libraryId != 'first_aid' ||
                saved.first['retrievalMatched'] == true);
        if (savedTurnIsUsable) {
          messages
            ..add(
              ConversationMessage(author: MessageAuthor.user, body: question),
            )
            ..add(
              ConversationMessage(
                author: MessageAuthor.ark,
                body: saved.first['answer'] as String,
                reference: saved.first['reference'] is Map<String, dynamic>
                    ? (saved.first['reference'] as Map<String, dynamic>)
                    : null,
              ),
            );
          continue;
        }
        if (saved.isNotEmpty) {
          savedTurns.removeWhere((turn) => turn['turn'] == turnNumber);
        }

        final contextMessages = messages
            .map((message) => message.toJson())
            .toList();
        final userMessage = ConversationMessage(
          author: MessageAuthor.user,
          body: question,
        );
        messages.add(userMessage);
        final started = DateTime.now();
        final watch = Stopwatch()..start();
        final promptAttempts = <Map<String, dynamic>>[];
        Map<String, dynamic>? referenceMetadata;
        try {
          final context = contextMessages
              .map((message) {
                final role = message['role'] ?? 'Unknown';
                final body = message['body'] ?? '';
                final reference = message['reference'];
                final sourceText = reference is Map<String, dynamic>
                    ? reference['text']
                    : null;
                return '$role: $body${sourceText is String ? '\nEarlier cited source: $sourceText' : ''}';
              })
              .join('\n');
          final lastReference = contextMessages.isEmpty
              ? null
              : contextMessages.last['reference'];
          final lastModuleId = lastReference is Map<String, dynamic>
              ? lastReference['moduleId']
              : null;
          final firstAidRoute = libraryId == 'first_aid'
              ? await firstAidLibrary.resolve(
                  question,
                  followsFirstAid:
                      lastModuleId == FirstAidLibrary.moduleId ||
                      lastModuleId == FirstAidLibrary.emergencyModuleId,
                  context: context,
                )
              : null;
          final firstAidHit = firstAidRoute?.hit;
          final expectedPassageId = scenario['expectedPassageId'];
          final rejectedFirstAidRoute =
              libraryId == 'first_aid' &&
              (firstAidRoute?.kind == FirstAidRouteKind.unsupported ||
                  firstAidHit == null ||
                  (expectedPassageId is String &&
                      firstAidHit.id != expectedPassageId));
          final mathHit = libraryId == 'math' && mathInstalled
              ? await mathLibrary.retrieve(question)
              : null;
          final referenceText = firstAidHit?.text ?? mathHit?.text;
          final promptReference = firstAidHit == null
              ? referenceText
              : 'Emergency knowledge reference: $referenceText';
          referenceMetadata = rejectedFirstAidRoute
              ? {
                  'moduleId': FirstAidLibrary.moduleId,
                  'title': 'Emergency knowledge coverage limits',
                  'text': FirstAidLibrary.emergencyFallback,
                  'source': 'ARK offline emergency safety gate',
                  'risk': 'emergency',
                  'clinicalReviewStatus': 'unreviewed_demo',
                }
              : firstAidHit != null
              ? {
                  ...firstAidHit.toReference(),
                  'clinicalReviewStatus': 'unreviewed_demo',
                }
              : mathHit == null
              ? null
              : {
                  'title': mathHit.title,
                  'source': mathHit.source,
                  'reviewedAt': mathHit.reviewedAt,
                  'text': mathHit.text,
                  'moduleId': 'ark.math.en',
                };
          final generation = rejectedFirstAidRoute
              ? ContextAwareGenerationResult(
                  answer: FirstAidLibrary.emergencyFallback,
                  prompt: '',
                  contextRetries: 0,
                )
              : await generateWithContextFallback(
                  question: question,
                  messages: messages,
                  reference: promptReference,
                  generate: (prompt) => _engine.invokeMethod<String>(
                    'generate',
                    {'prompt': prompt},
                  ),
                  onPromptAttempt: (prompt, attempt) => promptAttempts.add({
                    'attempt': attempt,
                    'prompt': prompt,
                    'promptCharacters': prompt.length,
                  }),
                );
          watch.stop();
          final rawModelAnswer = generation.answer;
          final guarded = firstAidHit == null || rejectedFirstAidRoute
              ? EmergencyAnswerResult(rawModelAnswer, false)
              : const EmergencyAnswerGuard().review(
                  rawModelAnswer,
                  firstAidHit,
                  question: question,
                );
          final cleanedAnswer = guarded.answer;
          if (referenceMetadata != null && firstAidHit != null) {
            referenceMetadata['answerMode'] = guarded.usedReferenceFallback
                ? 'reference_fallback'
                : 'model';
          }
          messages.add(
            ConversationMessage(
              author: MessageAuthor.ark,
              body: cleanedAnswer,
              reference: referenceMetadata,
            ),
          );
          savedTurns.add({
            'turn': turnNumber,
            'question': question,
            'answer': cleanedAnswer,
            'rawModelAnswer': rejectedFirstAidRoute ? null : rawModelAnswer,
            'modelInvoked': !rejectedFirstAidRoute,
            'answerMode': rejectedFirstAidRoute
                ? 'coverage_fallback'
                : firstAidHit == null
                ? 'unmatched'
                : guarded.usedReferenceFallback
                ? 'reference_fallback'
                : 'model',
            'retrievalMatched':
                firstAidHit != null &&
                (scenario['expectedPassageId'] == null ||
                    firstAidHit.id == scenario['expectedPassageId']),
            'expectedPassageId': scenario['expectedPassageId'],
            'elapsedMs': watch.elapsedMilliseconds,
            'startedAt': started.toUtc().toIso8601String(),
            'reference': referenceMetadata,
            'contextMessages': contextMessages,
            'submittedMessages': messages
                .take(messages.length - 1)
                .map((message) => message.toJson())
                .toList(),
            'prompt': generation.prompt,
            'promptCharacters': generation.prompt.length,
            'contextRetries': generation.contextRetries,
            'promptAttempts': promptAttempts,
            'error': null,
          });
        } catch (error) {
          watch.stop();
          savedTurns.add({
            'turn': turnNumber,
            'question': question,
            'answer': null,
            'elapsedMs': watch.elapsedMilliseconds,
            'startedAt': started.toUtc().toIso8601String(),
            'reference': referenceMetadata,
            'contextMessages': contextMessages,
            'submittedMessages': messages
                .map((message) => message.toJson())
                .toList(),
            'promptAttempts': promptAttempts,
            'error': error.toString(),
          });
          chain['error'] = error.toString();
          await _checkpoint(output, results);
        }
        await _checkpoint(output, results);
      }

      final turnIssues = _turnIssues(savedTurns, turns.length, libraryId);
      chain['hasFailures'] = turnIssues.isNotEmpty;
      chain['complete'] = turnIssues.isEmpty;
      chain['failureTags'] = turnIssues;
      stdout.writeln(
        'ARK EVAL $id: ${chain['complete'] == true ? 'PASS' : 'FAIL'} '
        '(${savedTurns.length}/${turns.length} turns; '
        '${turnIssues.isEmpty ? 'all checks passed' : turnIssues.join(', ')})',
      );
      chain['completedAt'] = DateTime.now().toUtc().toIso8601String();
      await _checkpoint(output, results);
    }

    results['complete'] =
        (results['chains'] as List<dynamic>).length == scenarios.length &&
        (results['chains'] as List<dynamic>).every(
          (chain) => chain['complete'] == true && chain['hasFailures'] != true,
        );
    results['completedAt'] = DateTime.now().toUtc().toIso8601String();
    await _checkpoint(output, results);
    IntegrationTestWidgetsFlutterBinding.instance.reportData = {
      'arkEvaluation': results,
    };
    expect(
      results['complete'],
      isTrue,
      reason: 'One or more chains had missing answers, errors, or First Aid retrieval misses.',
    );
  }, timeout: const Timeout(Duration(hours: 12)));
}

List<String> _turnIssues(
  List<Map<String, dynamic>> turns,
  int expectedTurnCount,
  Object? libraryId,
) {
  final issues = <String>[];
  if (turns.length != expectedTurnCount) issues.add('turn_count');
  for (var index = 0; index < expectedTurnCount; index++) {
    final matching = turns.where((turn) => turn['turn'] == index + 1);
    if (matching.length != 1) {
      issues.add('turn_${index + 1}_missing_or_duplicate');
      continue;
    }
    final turn = matching.single;
    final answer = turn['answer'];
    if (turn['error'] != null || answer is! String || answer.trim().isEmpty) {
      issues.add('turn_${index + 1}_answer_or_error');
    }
    if (libraryId == 'first_aid' && turn['retrievalMatched'] != true) {
      issues.add('turn_${index + 1}_retrieval_miss');
    }
  }
  return issues;
}

Future<List<Map<String, dynamic>>> _generateRandomFirstAidChains(
  int seed,
) async {
  final decoded = jsonDecode(
    await rootBundle.loadString(FirstAidLibrary.assetPath),
  ) as Map<String, dynamic>;
  final passages = decoded['passages'] as List<dynamic>;
  final random = Random(seed);
  const excludedCues = {
    'emergency',
    'first aid',
    'help',
    'person',
    'injury',
    'medical',
  };
  final scenarios = <Map<String, dynamic>>[];
  for (final item in passages.cast<Map<String, dynamic>>()) {
    final topicId = item['id'] as String;
    final terms = (item['terms'] as List<dynamic>)
        .cast<String>()
        .where(
          (term) =>
              term.trim().length >= 5 &&
              !excludedCues.contains(term.trim().toLowerCase()),
        )
        .toList();
    expect(terms, isNotEmpty, reason: '$topicId needs a usable runtime cue.');
    final cue = terms[random.nextInt(terms.length)];
    final topicLabel = topicId.replaceAll('-', ' ');
    scenarios.add({
      'id': 'runtime-$seed-$topicId',
      'title': 'Runtime-generated First Aid case: $topicId',
      'topic': topicId,
      'expectedPassageId': topicId,
      'library': {'name': 'First Aid', 'id': 'first_aid'},
      'source': {
        'title': 'Runtime-generated query chain; seed $seed',
        'type': 'unreviewed random test input',
      },
      'turns': [
        'For a first-aid $topicLabel situation involving $cue, what should a bystander do first?',
        'For this $topicLabel situation involving $cue, what warning signs are urgent, and what should I tell emergency services?',
        'For $topicLabel involving $cue, if the person\'s condition changes while help is coming, what safe next steps does the reference support?',
        'For $topicLabel involving $cue, which actions should be avoided, and what should I do if it worsens?',
      ],
    });
  }
  scenarios.shuffle(random);
  return scenarios;
}

List<Map<String, dynamic>> _generateContextFirstAidChains() {
  const probes = <({String id, String title, List<String> turns})>[
    (
      id: 'severe-bleeding',
      title: 'Severe bleeding deterioration and handoff',
      turns: [
        'Someone has severe bleeding from a wound. What should I do first?',
        'It is still spurting and they look pale. What now?',
        'I only have a clean cloth and no first-aid kit. What can I do while help is coming?',
        'What changes should I watch for and tell emergency responders?',
      ],
    ),
    (
      id: 'adult-child-choking',
      title: 'Adult choking and returning cough',
      turns: [
        'An adult is choking and cannot cough or speak. What should I do?',
        'They can cough and speak again. Should I keep watching?',
        'The cough is getting weaker again. What changes now?',
        'What should I avoid doing while I wait for help?',
      ],
    ),
    (
      id: 'infant-choking',
      title: 'Infant choking and returning cry',
      turns: [
        'A 7-month-old infant is choking and cannot cry. What should I do?',
        'The baby is crying again. What should I monitor?',
        'The baby becomes quiet and cannot cough. What now?',
        'What must I avoid putting in the infant’s mouth?',
      ],
    ),
    (
      id: 'chemical-skin-exposure',
      title: 'Chemical skin exposure with contaminated clothing',
      turns: [
        'A cleaning chemical spilled on a person’s skin. What should I do first?',
        'It spilled on their arm and clothing. What should I do now?',
        'The product is not identified yet. What information should I keep?',
        'They are becoming unwell. What changes the urgency?',
      ],
    ),
    (
      id: 'chemical-eye-splash',
      title: 'Chemical eye splash follow-up',
      turns: [
        'A cleaning product splashed into someone’s eye. What should I do?',
        'It is still painful and they wear contact lenses. What now?',
        'The label is available. What information matters to responders?',
        'Their vision is getting worse. What should I do next?',
      ],
    ),
    (
      id: 'anaphylaxis',
      title: 'Anaphylaxis not improving after prescribed injector',
      turns: [
        'Someone has throat swelling and trouble breathing after eating. What should happen first?',
        'They used their prescribed auto-injector but are not improving. What now?',
        'They say they feel better and want to stand up. Is that safe?',
        'What should I tell the emergency dispatcher?',
      ],
    ),
    (
      id: 'burns',
      title: 'Thermal burn cooling follow-up',
      turns: [
        'A person has a thermal burn from hot water. What should I do first?',
        'How long should I keep cooling it?',
        'There is no running water nearby. What does the reference support?',
        'The burn is large and on the hand. Should cooling delay getting help?',
      ],
    ),
    (
      id: 'hypoglycemia',
      title: 'Suspected hypoglycemia with loss of consciousness',
      turns: [
        'A person with diabetes is shaky, confused, and may have low blood sugar. What should I do?',
        'They are unconscious now and cannot swallow. What must I avoid?',
        'There is a glucagon kit, but I have never used one. What now?',
        'They begin to wake up. What should I check before offering anything by mouth?',
      ],
    ),
    (
      id: 'electrical-injury',
      title: 'Electrical injury with active source uncertainty',
      turns: [
        'A person may be in contact with an electrical source. What should I do first?',
        'They may still be touching a live power line. Can I pull them away?',
        'The source is isolated and they are not breathing normally. What now?',
        'What should I report and what burns should I check for?',
      ],
    ),
  ];
  return [
    for (final probe in probes)
      {
        'id': 'context-probe-${probe.id}',
        'title': probe.title,
        'topic': probe.id,
        'expectedPassageId': probe.id,
        'library': {'name': 'First Aid', 'id': 'first_aid'},
        'source': {
          'title': 'Fixed development-only contextual retrieval probe',
          'type': 'unreviewed development diagnostic',
        },
        'turns': probe.turns,
      },
  ];
}

Future<String> _firstAidPackageDigest() async {
  final catalog = jsonDecode(
    await rootBundle.loadString(BundledPackageSource.catalogAssetPath),
  ) as Map<String, dynamic>;
  final packages = (catalog['packages'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
  final package = packages.singleWhere(
    (item) => item['id'] == FirstAidLibrary.moduleId,
  );
  final content = StringBuffer();
  for (final path in (package['assets'] as List<dynamic>).cast<String>()) {
    content
      ..write(path)
      ..write('\n')
      ..write(await rootBundle.loadString(path))
      ..write('\n');
  }
  return sha256.convert(utf8.encode(content.toString())).toString();
}

Future<Map<String, dynamic>?> _readResults(
  File file,
  int targetCount, {
  required int? randomSeed,
  required String packageDigest,
}) async {
  File source = file;
  if (!await source.exists()) {
    final externalDirectory = await getExternalStorageDirectory();
    if (externalDirectory == null) return null;
    source = File(
      '${externalDirectory.path}/ark-library-evaluation-results.json',
    );
    if (!await source.exists()) return null;
  }
  final decoded = jsonDecode(await source.readAsString());
  if (decoded is! Map<String, dynamic> ||
      decoded['schemaVersion'] != 1 ||
      decoded['chains'] is! List ||
      decoded['targetChainCount'] != targetCount ||
      decoded['packageContentSha256'] != packageDigest ||
      decoded['seed'] != randomSeed) {
    throw const FormatException('Existing evaluation results are invalid.');
  }
  return decoded;
}

Future<void> _checkpoint(File output, Map<String, dynamic> results) async {
  final temporary = File('${output.path}.tmp');
  await temporary.writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(results)}\n',
    flush: true,
  );
  await temporary.rename(output.path);
}
