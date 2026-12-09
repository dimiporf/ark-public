import 'dart:convert';
import 'dart:math';
import 'dart:io';

import 'package:ark/first_aid_library.dart';
import 'package:ark/knowledge_package_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
// Test-only adapter for path_provider's platform interface.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

/// Held-out retrieval checks generated from an intent bank, not the prerecorded
/// dialogue chains. Expected IDs and safety claims are editorial evidence checks;
/// they are never derived from generated model answers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Override reproducibly with:
  // flutter test --dart-define=ARK_HELD_OUT_SEED=12345
  const seed = int.fromEnvironment('ARK_HELD_OUT_SEED', defaultValue: 20261209);
  const sampleSize = 10;
  late Directory supportDirectory;
  late PathProviderPlatform originalPathProvider;
  late FirstAidLibrary library;

  setUp(() async {
    originalPathProvider = PathProviderPlatform.instance;
    supportDirectory = await Directory.systemTemp.createTemp(
      'ark-held-out-rag-test-',
    );
    PathProviderPlatform.instance = _TestPathProvider(supportDirectory.path);
    library = FirstAidLibrary(
      catalog: LocalPackageCatalog(
        source: const BundledPackageSource(includeDrafts: true),
        supportDirectoryProvider: () async => supportDirectory,
      ),
    );
    await library.install(FirstAidLibrary.moduleId);
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  test(
    'retrieves evidence for ten runtime-generated single-turn queries',
    () async {
      final random = Random(seed);
      final intents = _intentBank.toList()..shuffle(random);
      final selected = intents.take(sampleSize).toList();
      final generated = <({String id, String query, List<String> claims})>[];

      for (final intent in selected) {
        final cue = intent.cues[random.nextInt(intent.cues.length)];
        final pattern = _queryPatterns[random.nextInt(_queryPatterns.length)];
        generated.add((
          id: intent.id,
          query: pattern(cue),
          claims: intent.claims,
        ));
      }

      // Keep an audit trail so a failed run can be reproduced exactly by its seed.
      // ignore: avoid_print
      print('Held-out retrieval seed=$seed; generated=${generated.length}');
      for (final item in generated) {
        // ignore: avoid_print
        print('${item.id}\t${item.query}');
        final hit = await library.retrieve(item.query);
        expect(hit?.id, item.id, reason: 'query: ${item.query}');
        expect(hit, isNotNull, reason: 'query: ${item.query}');
        expect(hit!.url, startsWith('https://'), reason: item.id);

        final passage = hit.text.toLowerCase();
        for (final claim in item.claims) {
          expect(
            passage,
            contains(claim.toLowerCase()),
            reason: '${item.id} must retain the reviewed safety claim: $claim',
          );
        }
      }
    },
  );

  test(
    'runtime-random topic and cue queries retrieve all 41 matching sources',
    () async {
      final decoded = jsonDecode(
        await rootBundle.loadString(FirstAidLibrary.assetPath),
      ) as Map<String, dynamic>;
      final passages = (decoded['passages'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final random = Random(seed ^ 0x41FA);
      expect(passages, hasLength(41));

      for (final passage in passages) {
        final topicId = passage['id'] as String;
        final terms = (passage['terms'] as List<dynamic>)
            .cast<String>()
            .where(
              (term) =>
                  term.trim().length >= 5 &&
                  !_genericCues.contains(term.trim().toLowerCase()),
            )
            .toList();
        expect(terms, isNotEmpty, reason: '$topicId needs a usable cue.');
        final cue = terms[random.nextInt(terms.length)];
        final topicLabel = topicId.replaceAll('-', ' ');
        final query =
            'For a first aid question about $topicLabel involving $cue, what '
            'should a bystander do first?';
        final route = await library.resolve(query);

        expect(route.kind, FirstAidRouteKind.supported, reason: query);
        expect(route.hit?.id, topicId, reason: query);
      }
    },
  );

  test('runtime-random high-risk follow-ups preserve chain context', () async {
    final chains = <({String id, String question, String context})>[
      (
        id: 'severe-bleeding',
        question: 'It is still spurting and they look pale. What now?',
        context: 'An adult has a deep wound with life-threatening bleeding.',
      ),
      (
        id: 'adult-child-choking',
        question: 'They can cough and speak again; should I keep watching?',
        context: 'An adult was choking and could not cough or speak.',
      ),
      (
        id: 'infant-choking',
        question: 'The baby is crying again. What should I monitor?',
        context: 'A 7-month-old infant had severe choking.',
      ),
      (
        id: 'chemical-skin-exposure',
        question: 'It spilled on their arm. What should I do?',
        context: 'A cleaning chemical exposure on a person’s skin.',
      ),
      (
        id: 'chemical-eye-splash',
        question: 'It splashed in their eye. What should I do?',
        context: 'A cleaning chemical splashed into one eye.',
      ),
      (
        id: 'anaphylaxis',
        question: 'They are not improving after five minutes. What next?',
        context: 'The person has anaphylaxis after an allergic reaction.',
      ),
      (
        id: 'burns',
        question: 'How long should I keep cooling it?',
        context: 'A person has a thermal burn from hot water.',
      ),
      (
        id: 'hypoglycemia',
        question: 'They are unconscious now and cannot swallow.',
        context: 'A person with diabetes may have low blood sugar.',
      ),
      (
        id: 'electrical-injury',
        question:
            'They may still be touching the live source. Can I pull them away?',
        context: 'A person has an electric shock near a power line.',
      ),
    ];

    for (final chain in chains) {
      final route = await library.resolve(
        chain.question,
        followsFirstAid: true,
        context: chain.context,
      );
      expect(
        route.kind,
        FirstAidRouteKind.supported,
        reason: '${chain.id}: ${chain.question}',
      );
      expect(route.hit?.id, chain.id, reason: '${chain.id}: ${chain.question}');
    }
  });
}

const _genericCues = {
  'emergency',
  'first aid',
  'help',
  'person',
  'injury',
  'medical',
};

typedef _Intent = ({String id, List<String> cues, List<String> claims});

const _intentBank = <_Intent>[
  (
    id: 'scene-safety',
    cues: [
      'someone is unresponsive and only gasping',
      'a person is not breathing normally',
    ],
    claims: [
      'first check that the scene is safe',
      'contact local emergency services now',
    ],
  ),
  (
    id: 'severe-bleeding',
    cues: [
      'life-threatening bleeding from a wound',
      'heavy bleeding from a leg cut',
    ],
    claims: [
      'firm, continuous direct pressure',
      'do not remove an embedded object',
    ],
  ),
  (
    id: 'adult-child-choking',
    cues: [
      'an adult choking and unable to cough or speak',
      'a child choking and unable to breathe effectively',
    ],
    claims: [
      '5 back blows followed by 5 abdominal thrusts',
      'do not do a blind finger sweep',
    ],
  ),
  (
    id: 'infant-choking',
    cues: [
      'a baby choking and unable to breathe',
      'an infant with severe choking',
    ],
    claims: [
      '5 back blows alternating with 5 chest thrusts',
      'do not use abdominal thrusts',
    ],
  ),
  (
    id: 'burns',
    cues: ['a hot water burn', 'a thermal burn from a hot surface'],
    claims: [
      'clean, cool running water',
      'do not use ice, butter, oil, or toothpaste',
    ],
  ),
  (
    id: 'anaphylaxis',
    cues: [
      'tongue swelling and trouble breathing after eating',
      'a rapidly worsening allergic reaction with throat swelling',
    ],
    claims: [
      'contact local emergency services immediately',
      'prescribed adrenaline auto-injector',
    ],
  ),
  (
    id: 'poisoning',
    cues: [
      'someone swallowed a household chemical',
      'a possible poisoning after ingesting a substance',
    ],
    claims: [
      'do not induce vomiting',
      'keep the product container or label available',
    ],
  ),
  (
    id: 'snakebite',
    cues: [
      'a suspected venomous snakebite',
      'a venomous snake bite on the hand',
    ],
    claims: ['get medical care immediately', 'do not cut or suck the wound'],
  ),
  (
    id: 'heat-stroke',
    cues: [
      'someone confused after heat exposure',
      'collapse and confusion in very hot weather',
    ],
    claims: [
      'contact local emergency services immediately',
      'do not give anything to drink to someone who is confused',
    ],
  ),
  (
    id: 'hypothermia',
    cues: [
      'shivering after cold exposure',
      'someone unusually drowsy in very cold weather',
    ],
    claims: [
      'move the person to shelter',
      'do not rub the limbs or use direct intense heat',
    ],
  ),
  (
    id: 'stroke',
    cues: [
      'face drooping with slurred speech',
      'sudden arm weakness and confused speech',
    ],
    claims: ['note when symptoms began', 'do not wait to see if symptoms pass'],
  ),
  (
    id: 'seizure',
    cues: ['someone having a seizure', 'a person having convulsions'],
    claims: ['do not restrain them', 'do not put anything in their mouth'],
  ),
  (
    id: 'ankle-fracture',
    cues: [
      'a painful swollen ankle after a fall',
      'a hiker twisted an ankle far from a trailhead',
    ],
    claims: ['possible fracture', 'without moving or straightening'],
  ),
];

final List<String Function(String cue)> _queryPatterns = [
  (cue) => 'In this situation: $cue. What should I do first?',
  (cue) =>
      'A person is facing this situation: $cue. What is the safest response?',
  (cue) => 'Describe safe immediate first-aid steps for this case: $cue.',
];
