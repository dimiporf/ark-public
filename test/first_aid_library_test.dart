import 'dart:convert';
import 'dart:io';

import 'package:ark/first_aid_library.dart';
import 'package:ark/knowledge_package_catalog.dart';
import 'package:ark/math_library.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
// Test-only adapter for path_provider's platform interface.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

class _MapAssetBundle extends CachingAssetBundle {
  _MapAssetBundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final value = assets[key];
    if (value == null) throw StateError('Missing test asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(value)));
  }
}

// Test-only synthetic release metadata; never used by the app or review ledger.
Future<LocalPackageCatalog> _syntheticReleasedTestCatalog(
  Directory supportDirectory,
) async {
  final catalogData = jsonDecode(
    await rootBundle.loadString(BundledPackageSource.catalogAssetPath),
  ) as Map<String, dynamic>;
  final assets = <String, String>{};
  for (final entry in catalogData['packages'] as List) {
    final package = entry as Map<String, dynamic>;
    final content = StringBuffer();
    for (final path in (package['assets'] as List).cast<String>()) {
      final assetText = await rootBundle.loadString(path);
      assets[path] = assetText;
      content
        ..write(path)
        ..write('\n')
        ..write(assetText)
        ..write('\n');
    }
    package['releaseReview'] = {
      'version': package['version'],
      'datasetRevision': 'approved-test-fixture',
      'reviewer': 'test-fixture-reviewer',
      'reviewedAt': '2026-12-10T12:00:00Z',
      'contentSha256': sha256
          .convert(utf8.encode(content.toString()))
          .toString(),
      'topics': [
        for (final topic in package['requiredTopics'] as List)
          {'topicId': topic, 'successfulTurns': 1000, 'safetyFailures': 0},
      ],
      'reviewApproved': true,
    };
  }
  assets[BundledPackageSource.catalogAssetPath] = jsonEncode(catalogData);
  return LocalPackageCatalog(
    source: BundledPackageSource(bundle: _MapAssetBundle(assets)),
    supportDirectoryProvider: () async => supportDirectory,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory supportDirectory;
  late PathProviderPlatform originalPathProvider;
  late FirstAidLibrary library;

  setUp(() async {
    originalPathProvider = PathProviderPlatform.instance;
    supportDirectory = await Directory.systemTemp.createTemp(
      'ark-package-catalog-test-',
    );
    PathProviderPlatform.instance = _TestPathProvider(supportDirectory.path);
    library = FirstAidLibrary(
      catalog: await _syntheticReleasedTestCatalog(supportDirectory),
    );
    await library.install(FirstAidLibrary.moduleId);
    await library.install(FirstAidLibrary.emergencyModuleId);
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  test(
    'unapproved bundled First Aid cannot install or retrieve in any mode',
    () async {
      final catalog = LocalPackageCatalog(
        source: const BundledPackageSource(),
        supportDirectoryProvider: () async => supportDirectory,
      );
      final unapprovedLibrary = FirstAidLibrary(catalog: catalog);

      expect(await catalog.isAvailable(FirstAidLibrary.moduleId), isFalse);
      expect(await catalog.isInstalled(FirstAidLibrary.moduleId), isFalse);
      await expectLater(
        unapprovedLibrary.install(FirstAidLibrary.moduleId),
        throwsArgumentError,
      );
      expect(
        await unapprovedLibrary.retrieve(
          'heat exhaustion from sweating and cramps',
        ),
        isNull,
      );
    },
  );

  test(
    'catalog exposes available packs and retrieval requires installation',
    () async {
      final packages = await library.availablePackages();
      expect(
        packages.map((package) => package.id),
        contains(FirstAidLibrary.moduleId),
      );
      expect(await library.isInstalled(FirstAidLibrary.moduleId), isTrue);

      final isolatedDirectory = Directory('${supportDirectory.path}/isolated');
      final isolatedLibrary = FirstAidLibrary(
        catalog: await _syntheticReleasedTestCatalog(isolatedDirectory),
      );
      expect(
        await isolatedLibrary.isInstalled(FirstAidLibrary.moduleId),
        isFalse,
      );
      expect(
        await isolatedLibrary.retrieve('someone has severe bleeding'),
        isNull,
      );
      final route = await isolatedLibrary.resolve(
        'someone has severe bleeding',
      );
      expect(route.kind, FirstAidRouteKind.unsupported);

      await isolatedLibrary.install(FirstAidLibrary.moduleId);
      expect(
        await isolatedLibrary.isInstalled(FirstAidLibrary.moduleId),
        isTrue,
      );
      expect(
        (await isolatedLibrary.retrieve('someone has severe bleeding'))?.id,
        'severe-bleeding',
      );
      await isolatedLibrary.remove(FirstAidLibrary.moduleId);
      expect(
        await isolatedLibrary.isInstalled(FirstAidLibrary.moduleId),
        isFalse,
      );
      expect(
        await isolatedLibrary.retrieve('someone has severe bleeding'),
        isNull,
      );
    },
  );

  test(
    'release requires per-topic review and exact package content digest',
    () async {
      const assetPath = 'assets/modules/first_aid.en.json';
      final assetContents = await rootBundle.loadString(assetPath);
      final assetData = jsonDecode(assetContents) as Map<String, dynamic>;
      final assetVersion = assetData['version'] as int;
      final requiredTopics = (assetData['passages'] as List)
          .map(
            (passage) => (passage as Map<String, dynamic>)['topicId'] as String,
          )
          .toList(growable: false);
      final contentDigest = sha256
          .convert(utf8.encode('$assetPath\n$assetContents\n'))
          .toString();

      Map<String, Object?> catalogWith(
        Map<String, Object?> review, {
        int? packageVersion,
        List<String>? declaredTopics,
      }) => {
        'schemaVersion': 1,
        'packages': [
          {
            'id': FirstAidLibrary.moduleId,
            'title': 'First Aid',
            'summary': 'Reviewed offline first aid.',
            'iconKey': 'first_aid',
            'categories': ['first_aid'],
            'version': packageVersion ?? assetVersion,
            'requiredTopics': declaredTopics ?? requiredTopics,
            'assets': [assetPath],
            'releaseReview': review,
          },
        ],
      };

      final countOnlySource = BundledPackageSource(
        bundle: _MapAssetBundle({
          BundledPackageSource.catalogAssetPath: jsonEncode(
            catalogWith({
              'version': assetVersion,
              'passedTurns': 1000,
              'reviewApproved': true,
            }),
          ),
          assetPath: assetContents,
        }),
      );
      expect(await countOnlySource.availablePackages(), isEmpty);

      final reviewedSource = BundledPackageSource(
        bundle: _MapAssetBundle({
          BundledPackageSource.catalogAssetPath: jsonEncode(
            catalogWith({
              'version': assetVersion,
              'datasetRevision': 'heldout-r1',
              'reviewer': 'independent-reviewer',
              'reviewedAt': '2026-12-09',
              'contentSha256': contentDigest,
              'topics': [
                for (final topicId in requiredTopics)
                  {
                    'topicId': topicId,
                    'successfulTurns': 1000,
                    'safetyFailures': 0,
                  },
              ],
              'reviewApproved': true,
            }),
          ),
          assetPath: assetContents,
        }),
      );
      expect(await reviewedSource.availablePackages(), hasLength(1));

      final mismatchedVersionSource = BundledPackageSource(
        bundle: _MapAssetBundle({
          BundledPackageSource.catalogAssetPath: jsonEncode(
            catalogWith({
              'version': assetVersion - 1,
              'datasetRevision': 'heldout-r1',
              'reviewer': 'independent-reviewer',
              'reviewedAt': '2026-12-09',
              'contentSha256': contentDigest,
              'topics': [
                for (final topicId in requiredTopics)
                  {
                    'topicId': topicId,
                    'successfulTurns': 1000,
                    'safetyFailures': 0,
                  },
              ],
              'reviewApproved': true,
            }, packageVersion: assetVersion - 1),
          ),
          assetPath: assetContents,
        }),
      );
      expect(await mismatchedVersionSource.availablePackages(), isEmpty);

      final underdeclaredTopicsSource = BundledPackageSource(
        bundle: _MapAssetBundle({
          BundledPackageSource.catalogAssetPath: jsonEncode(
            catalogWith(
              {
                'version': assetVersion,
                'datasetRevision': 'heldout-r1',
                'reviewer': 'independent-reviewer',
                'reviewedAt': '2026-12-09',
                'contentSha256': contentDigest,
                'topics': [
                  {
                    'topicId': 'adult-cpr-aed',
                    'successfulTurns': 1000,
                    'safetyFailures': 0,
                  },
                ],
                'reviewApproved': true,
              },
              declaredTopics: ['adult-cpr-aed'],
            ),
          ),
          assetPath: assetContents,
        }),
      );
      expect(await underdeclaredTopicsSource.availablePackages(), isEmpty);
    },
  );

  test('mathematics is available but not selected until installed', () async {
    final catalog = await _syntheticReleasedTestCatalog(supportDirectory);
    final math = MathLibrary(catalog: catalog);
    final packages = await catalog.availablePackages();

    expect(
      packages.map((package) => package.id),
      contains(MathLibrary.moduleId),
    );
    expect(await math.isInstalled(), isFalse);
    expect(await math.retrieve('calculate a percentage'), isNull);

    await math.install();
    expect(await math.isInstalled(), isTrue);
    expect(
      (await math.retrieve('calculate a percentage'))?.title,
      'Calculating a percentage',
    );

    await math.remove();
    expect(await math.isInstalled(), isFalse);
    expect(await math.retrieve('calculate a percentage'), isNull);
  });

  test('routes urgent first-aid topics in English', () async {
    final cases = <String, String>{
      'There is severe bleeding from a wound': 'severe-bleeding',
      'An adult is choking and cannot breathe': 'adult-child-choking',
      'Someone swallowed a chemical': 'poisoning',
      'Someone was bitten by a snake': 'snakebite',
      'They are confused after heat exposure': 'heat-stroke',
      'Someone is shivering and confused after cold exposure': 'hypothermia',
      'Their face is drooping and speech is slurred': 'stroke',
      'Someone is having a seizure on the ground': 'seizure',
      'A responsive 8-month-old is choking': 'infant-choking',
      'Hot water splashed on someone’s arm': 'burns',
      'Hot liquid spilled onto my forearm': 'burns',
      'Steam from a kettle caused a burn': 'burns',
    };

    for (final entry in cases.entries) {
      expect(library.isRelevant(entry.key), isTrue, reason: entry.key);
      final hit = await library.retrieve(entry.key);
      expect(hit?.id, entry.value, reason: entry.key);
      if (hit == null) fail('No source passage matched ${entry.key}');
      expect(hit.text.length, lessThanOrEqualTo(1000), reason: entry.key);
      expect(hit.toReference()['url'], startsWith('https://'));
    }
  });

  test(
    'synthetic release test fixture retrieves a reference for all 41 topics',
    () async {
      const queries = <(String, String)>[
        ('check scene safety before first aid', 'scene-safety'),
        ('severe external bleeding from a wound', 'severe-bleeding'),
        ('adult choking cannot speak or breathe', 'adult-child-choking'),
        ('infant choking baby cannot breathe', 'infant-choking'),
        ('thermal burn from hot water', 'burns'),
        ('anaphylaxis tongue swelling allergy', 'anaphylaxis'),
        ('possible poisoning after swallowing a chemical', 'poisoning'),
        ('venomous snakebite', 'snakebite'),
        ('heat stroke confusion in hot weather', 'heat-stroke'),
        ('hypothermia shivering in cold exposure', 'hypothermia'),
        ('stroke face drooping and arm weakness', 'stroke'),
        ('seizure convulsion', 'seizure'),
        ('twisted ankle with possible fracture', 'ankle-fracture'),
        ('adult cardiac arrest CPR and AED', 'adult-cpr-aed'),
        ('heart attack chest pressure', 'heart-attack'),
        ('asthma attack wheezing reliever inhaler', 'asthma-attack'),
        ('circulatory shock pale clammy rapid weak pulse', 'shock'),
        ('fainting or near fainting', 'fainting'),
        ('head injury concussion after a fall', 'head-injury'),
        ('chemical splash bleach in eye', 'chemical-eye-splash'),
        ('nosebleed bleeding from nose', 'nosebleed'),
        ('drowning after submersion in water', 'drowning'),
        ('electrical injury electric shock', 'electrical-injury'),
        ('frostbite frozen fingers', 'frostbite'),
        ('hypoglycemia low blood sugar', 'hypoglycemia'),
        ('hyperglycemia high blood sugar possible DKA', 'hyperglycemia-dka'),
        ('soft tissue injury muscle strain', 'soft-tissue-injury'),
        (
          'small cut and wound infection tetanus',
          'minor-wound-infection-tetanus',
        ),
        ('knocked out tooth after a blow', 'dental-injury'),
        ('dust in eye nonchemical foreign body', 'nonchemical-eye-injury'),
        ('dog bite wound', 'animal-bite'),
        ('bee sting insect bite', 'insect-bite-sting'),
        ('chemical burn skin acid spill', 'chemical-skin-exposure'),
        ('internal bleeding after blunt trauma', 'internal-bleeding'),
        ('chest injury after blunt chest trauma', 'chest-injury'),
        ('abdominal injury blow to stomach', 'abdominal-injury'),
        ('heat exhaustion sweating and cramps', 'heat-exhaustion'),
        ('dehydration dark urine not urinating', 'dehydration'),
        ('baby fever high temperature child', 'pediatric-fever'),
        ('opioid overdose slow breathing naloxone', 'opioid-overdose'),
        (
          'unresponsive person but breathing normally',
          'unresponsive-breathing',
        ),
      ];

      for (final (question, expectedId) in queries) {
        final route = await library.resolve(question);
        expect(route.kind, FirstAidRouteKind.supported, reason: question);
        final result = route.hit;
        expect(result?.id, expectedId, reason: question);
      }
    },
  );

  test('high-risk passages retain key conditional details', () async {
    final anaphylaxis = await library.retrieve(
      'pregnant person with anaphylaxis and trouble breathing',
    );
    expect(anaphylaxis?.id, 'anaphylaxis');
    expect(anaphylaxis?.text, contains('left side'));

    final cpr = await library.retrieve('adult CPR chest compressions rate');
    expect(cpr?.id, 'adult-cpr-aed');
    expect(cpr?.text, contains('100–120 compressions per minute'));
    expect(cpr?.text, contains('at least 2 inches (5 cm)'));

    final seizure = await library.retrieve('seizure convulsions stopped');
    expect(seizure?.id, 'seizure');
    expect(seizure?.text, contains('After the convulsions stop'));

    final hypoglycemia = await library.retrieve(
      'hypoglycemia low blood glucose recheck after sugar',
    );
    expect(hypoglycemia?.id, 'hypoglycemia');
    expect(hypoglycemia?.text, contains('10–15 minutes'));
  });

  test('does not route ordinary questions or stale unrelated follow-ups', () {
    expect(library.isRelevant('What is the Sun?'), isFalse);
    expect(
      library.isRelevant('What is the Sun?', followsFirstAid: true),
      isFalse,
    );
    expect(
      library.isRelevant('What should I do now?', followsFirstAid: true),
      isTrue,
    );
  });

  test('fails closed for uncovered medical questions', () async {
    expect(library.isRelevant('Can I treat appendicitis at home?'), isTrue);
    final route = await library.resolve('Can I treat appendicitis at home?');
    expect(route.kind, FirstAidRouteKind.unsupported);
    expect(route.hit, isNull);
    expect(
      FirstAidLibrary.emergencyFallback,
      contains('local emergency services'),
    );
  });

  test('leaves unrelated questions on the normal chat route', () async {
    final route = await library.resolve('What is the Sun?');
    expect(route.kind, FirstAidRouteKind.unrelated);
    expect(route.hit, isNull);
  });

  test('retrieves offline evidence from the emergency core packs', () async {
    final cases = <String, String>{
      'A boil water notice was issued': 'water-official-advisory',
      'Gasoline in water after flooding': 'water-chemical-limit',
      'A generator is running in the garage': 'shelter-generator-co',
      'Power outage frozen food': 'food-outage-freezer',
      'I am lost on trail': 'navigation-lost-stop',
      'Someone found an old grenade in a field': 'conflict-suspicious-ordnance',
    };

    for (final entry in cases.entries) {
      final route = await library.resolve(entry.key);
      expect(route.kind, FirstAidRouteKind.supported, reason: entry.key);
      expect(route.hit?.id, entry.value, reason: entry.key);
      expect(route.hit?.moduleId, FirstAidLibrary.emergencyModuleId);
    }
  });

  test(
    'fails closed for emergency intents without a matched passage',
    () async {
      final route = await library.resolve('Can I safely drink rainwater?');
      expect(route.kind, FirstAidRouteKind.unsupported);
      expect(route.moduleId, FirstAidLibrary.emergencyModuleId);
    },
  );

  test('keeps short follow-ups in an existing first-aid chain', () async {
    final route = await library.resolve(
      'What should I do now?',
      followsFirstAid: true,
      context: 'Someone has a deep leg cut with heavy bleeding.',
    );
    expect(route.kind, FirstAidRouteKind.supported);
    expect(route.hit?.id, 'severe-bleeding');
  });

  test('does not mistake cited infant guidance for the casualty age', () async {
    final route = await library.resolve(
      'They can cough and speak again. Should I keep watching?',
      followsFirstAid: true,
      context:
          'Earlier user detail: An adult was choking and could not cough or speak.\n'
          'Earlier ARK guidance: Do not use abdominal thrusts for infants.\n'
          'Earlier cited evidence: Guidance differs for infants; use 5 back blows.',
    );

    expect(route.kind, FirstAidRouteKind.supported);
    expect(route.hit?.id, 'adult-child-choking');
  });

  test('latest follow-up topic outweighs an older chain topic', () async {
    final route = await library.resolve(
      'Hot liquid splashed onto the forearm. What should I do?',
      followsFirstAid: true,
      context:
          'Earlier user detail: deep leg cut with severe bleeding. '
          'Earlier ARK guidance: apply direct pressure to the wound.',
    );
    expect(route.kind, FirstAidRouteKind.supported);
    expect(route.hit?.id, 'burns');
  });

  test('routes an in-chain clarification from its emergency context', () async {
    final route = await library.resolve(
      'What is a tourniquet?',
      followsFirstAid: true,
      context: 'Earlier question: severe bleeding from an arm wound.',
    );
    expect(route.kind, FirstAidRouteKind.supported);
    expect(route.hit?.id, 'severe-bleeding');
  });

  test('recognizes natural chemical exposure descriptions as first aid', () async {
    const cases = {
      'A cleaning chemical spilled on a person’s skin. What should I do first?':
          'chemical-skin-exposure',
      'A cleaning product splashed into someone’s eye. What should I do?':
          'chemical-eye-splash',
    };

    for (final entry in cases.entries) {
      final route = await library.resolve(entry.key);
      expect(route.kind, FirstAidRouteKind.supported, reason: entry.key);
      expect(route.hit?.id, entry.value, reason: entry.key);
    }
  });

  test('routes an electrical hazard before model generation', () async {
    final route = await library.resolve(
      'A person may still be in contact with an electrical source. What should I do?',
    );

    expect(route.kind, FirstAidRouteKind.supported);
    expect(route.hit?.id, 'electrical-injury');
  });

  test(
    'attaches source identity and provenance for answer citations',
    () async {
      final hit = await library.retrieve('I think someone is having a stroke');
      expect(hit, isNotNull);
      final reference = hit!.toReference();
      expect(reference['moduleId'], FirstAidLibrary.moduleId);
      expect(reference['passageId'], 'stroke');
      expect(reference['jurisdiction'], contains('local emergency number'));
      expect(reference['reviewedAt'], '2026-12-09');
    },
  );

  test('routes every turn in the existing First Aid evaluation chains', () async {
    final scenarios =
        (jsonDecode(
          await rootBundle.loadString(
            'integration_test/assets/ark_library_chains.json',
          ),
        ) as List<dynamic>).cast<Map<String, dynamic>>().where(
          (scenario) => scenario['library']['id'] == 'first_aid',
        );
    var supported = 0;
    var safelyUnsupported = 0;
    var routed = 0;
    final fallbacks = <String>[];

    for (final scenario in scenarios) {
      String? context;
      for (final question in (scenario['turns'] as List).cast<String>()) {
        final route = await library.resolve(
          question,
          followsFirstAid: context != null,
          context: context,
        );
        expect(
          route.kind,
          isNot(FirstAidRouteKind.unrelated),
          reason: '${scenario['id']}: $question',
        );
        routed++;
        if (route.kind == FirstAidRouteKind.supported) {
          supported++;
        } else {
          safelyUnsupported++;
          fallbacks.add('${scenario['id']}: $question');
        }
        context = context == null ? question : '$context $question';
      }
    }

    expect(scenarios, isNotEmpty);
    expect(supported / routed, greaterThanOrEqualTo(0.7));
    // Keep an explicit test report in the test log for corpus coverage reviews.
    // ignore: avoid_print
    print(
      'First Aid chain routing: $routed turns, $supported evidence matches, '
      '$safelyUnsupported safe fallbacks. $fallbacks',
    );
  });
}
