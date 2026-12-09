import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'knowledge_package_catalog.dart';

/// A short, source-backed first-aid passage bundled for offline retrieval.
class FirstAidHit {
  const FirstAidHit({
    required this.moduleId,
    required this.id,
    required this.title,
    required this.text,
    required this.source,
    required this.url,
    required this.reviewedAt,
    required this.jurisdiction,
    required this.risk,
    this.isBasicDemo = false,
  });

  final String moduleId;
  final String id;
  final String title;
  final String text;
  final String source;
  final String url;
  final String reviewedAt;
  final String jurisdiction;
  final String risk;
  final bool isBasicDemo;

  factory FirstAidHit.fromJson(Map<String, dynamic> item) => FirstAidHit(
    moduleId: item['moduleId'] as String? ?? FirstAidLibrary.moduleId,
    id: item['id'] as String,
    title: item['title'] as String,
    text: item['text'] as String,
    source: item['source'] as String,
    url: item['url'] as String,
    reviewedAt: item['reviewedAt'] as String,
    jurisdiction: item['jurisdiction'] as String,
    risk: item['risk'] as String,
    isBasicDemo: item['isBasicDemo'] == true,
  );

  Map<String, dynamic> toReference() => {
    'moduleId': moduleId,
    'passageId': id,
    'title': title,
    'text': text,
    'source': source,
    'url': url,
    'reviewedAt': reviewedAt,
    'jurisdiction': jurisdiction,
    'risk': risk,
  };
}

enum FirstAidRouteKind { unrelated, supported, unsupported }

class FirstAidRoute {
  const FirstAidRoute._(this.kind, this.hit, this.moduleId);

  const FirstAidRoute.unrelated()
    : this._(FirstAidRouteKind.unrelated, null, null);
  const FirstAidRoute.unsupported(String moduleId)
    : this._(FirstAidRouteKind.unsupported, null, moduleId);
  FirstAidRoute.supported(FirstAidHit hit)
    : this._(FirstAidRouteKind.supported, hit, hit.moduleId);

  final FirstAidRouteKind kind;
  final FirstAidHit? hit;
  final String? moduleId;
}

/// Performs conservative local keyword retrieval over the bundled first-aid pack.
class FirstAidLibrary {
  const FirstAidLibrary({
    this.catalog = const LocalPackageCatalog(),
    this.includeBasicDemo = false,
  });

  final LocalPackageCatalog catalog;
  final bool includeBasicDemo;

  static const assetPath = 'assets/modules/first_aid.en.json';
  static const emergencyAssetPath = 'assets/modules/emergency_core.en.json';
  static const moduleId = 'ark.first_aid.en';
  static const emergencyModuleId = 'ark.emergency_core.en';
  static const nearbyWaterPassageId = 'water-nearby-sources';
  static const _nearbyWaterTerms = [
    'water nearby',
    'nearby water',
    'water near me',
    'find water',
    'find drinking water',
    'where to look for water',
  ];
  static const _version = 7;
  static const _emergencyVersion = 2;

  static const emergencyFallback =
      'I do not have a sufficiently matched first-aid reference for this situation. '
      'If anyone may be in immediate danger, contact local emergency services or a '
      'poison information service now and follow their instructions. Do not rely on '
      'this offline assistant for diagnosis or treatment.';

  Future<List<KnowledgePackage>> availablePackages() =>
      catalog.availablePackages();

  Future<bool> isInstalled(String id) => catalog.isInstalled(id);

  Future<bool> isAvailable(String id) => catalog.isAvailable(id);

  Future<void> install(String id) => catalog.install(id);

  Future<void> remove(String id) => catalog.remove(id);

  Future<List<Map<String, dynamic>>> _load() async {
    final firstAidDocuments = await catalog.loadInstalled(moduleId);
    final emergencyDocuments = await catalog.loadInstalled(emergencyModuleId);
    return [
      for (final document in firstAidDocuments)
        ..._decodePack(document, moduleId, _version),
      for (final document in emergencyDocuments)
        ..._decodePack(document, emergencyModuleId, _emergencyVersion),
      // The small bundled demo is independent of downloadable package status.
      if (kDebugMode && includeBasicDemo && firstAidDocuments.isEmpty)
        ..._decodePack(
          await rootBundle.loadString('assets/modules/basic_first_aid.en.json'),
          moduleId,
          _version,
          isBasicDemo: true,
        ),
      if (kDebugMode && includeBasicDemo && emergencyDocuments.isEmpty)
        ..._decodePack(
          await rootBundle.loadString(
            'assets/modules/basic_emergency_core.en.json',
          ),
          emergencyModuleId,
          _emergencyVersion,
          isBasicDemo: true,
        ),
    ];
  }

  List<Map<String, dynamic>> _decodePack(
    String rawJson,
    String expectedId,
    int expectedVersion, {
    bool isBasicDemo = false,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic> ||
        decoded['id'] != expectedId ||
        decoded['version'] != expectedVersion ||
        decoded['passages'] is! List) {
      throw FormatException('Unsupported knowledge pack: $expectedId.');
    }
    final passages = (decoded['passages'] as List)
        .whereType<Map<String, dynamic>>()
        .toList();
    if (passages.isEmpty ||
        passages.any(
          (passage) =>
              passage['id'] is! String ||
              passage['title'] is! String ||
              passage['text'] is! String ||
              passage['terms'] is! List ||
              passage['source'] is! String ||
              passage['url'] is! String ||
              passage['reviewedAt'] is! String ||
              passage['jurisdiction'] is! String,
        )) {
      throw FormatException('Invalid passage in knowledge pack: $expectedId.');
    }
    return passages
        .map(
          (passage) => {
            ...passage,
            'moduleId': expectedId,
            'isBasicDemo': isBasicDemo,
          },
        )
        .toList();
  }

  /// Returns true only for explicit first-aid/medical intent or an in-chain follow-up.
  bool isRelevant(String question, {bool followsFirstAid = false}) {
    final normalized = _normalize(question);
    if (_mentionsChemicalExposure(normalized)) return true;
    if (_mentionsElectricalInjury(normalized)) return true;
    if (_highRiskTerms.any(
      (term) => _containsTerm(normalized, _normalize(term)),
    )) {
      return true;
    }
    if (_emergencyTerms.any(
      (term) => _containsTerm(normalized, _normalize(term)),
    )) {
      return true;
    }
    if (!followsFirstAid) return false;
    return _followUpTerms.any((term) => _containsTerm(normalized, term));
  }

  /// Resolves intent and evidence together so unsupported medical questions fail closed.
  Future<FirstAidRoute> resolve(
    String question, {
    bool followsFirstAid = false,
    String? context,
  }) async {
    // An explicit switch to finding water takes precedence over medical history.
    final normalized = _normalize(question);
    if (!_isFirstAidIntent(question) &&
        _nearbyWaterTerms.any((term) => _containsTerm(normalized, term))) {
      final passages = await _load();
      for (final passage in passages) {
        if (passage['id'] == nearbyWaterPassageId) {
          return FirstAidRoute.supported(FirstAidHit.fromJson(passage));
        }
      }
      return const FirstAidRoute.unsupported(emergencyModuleId);
    }
    final hasEmergencyContext =
        followsFirstAid && context?.trim().isNotEmpty == true;
    if (!hasEmergencyContext && !isRelevant(question)) {
      if (kDebugMode && includeBasicDemo) {
        final hit = await retrieve(question);
        if (hit != null && hit.isBasicDemo) return FirstAidRoute.supported(hit);
      }
      return const FirstAidRoute.unrelated();
    }
    final hit = await retrieve(
      question,
      context: hasEmergencyContext ? context : null,
    );
    return hit == null
        ? FirstAidRoute.unsupported(
            _isFirstAidIntent('$question ${context ?? ''}')
                ? moduleId
                : emergencyModuleId,
          )
        : FirstAidRoute.supported(hit);
  }

  Future<FirstAidHit?> retrieve(String question, {String? context}) async {
    final normalized = _normalize(question);
    final normalizedUserContext = _normalize(
      _userAuthoredContext(context ?? ''),
    );
    final normalizedContext = normalizedUserContext;
    final normalizedConversation = '$normalized $normalizedUserContext';
    final passages = await _load();
    final mentionsInfant =
        _containsTerm(normalizedConversation, 'infant') ||
        _containsTerm(normalizedConversation, 'baby') ||
        RegExp(r'\b\d+[- ]?months?\b').hasMatch(normalizedConversation) ||
        _containsTerm(normalizedConversation, 'under 1 year');
    final mentionsInfantChoking =
        mentionsInfant &&
        (_containsTerm(normalizedConversation, 'choking') ||
            _containsTerm(normalizedConversation, 'choke') ||
            _containsTerm(normalizedConversation, 'airway'));
    FirstAidHit? best;
    var bestScore = 0.0;
    for (final passage in passages) {
      final terms = (passage['terms'] as List).cast<String>();
      var score = 0.0;
      for (final term in terms) {
        final normalizedTerm = _normalize(term);
        if (_containsTerm(normalized, normalizedTerm)) {
          score += _termWeight(normalizedTerm) * 3.0;
        } else if (normalizedContext.isNotEmpty &&
            _containsTerm(normalizedContext, normalizedTerm)) {
          score += _termWeight(normalizedTerm) * 0.35;
        }
      }
      score += _explicitTopicBoost(
        normalizedConversation,
        passage['id'] as String,
      );
      if (mentionsInfantChoking && passage['id'] == 'infant-choking') {
        score += 300;
      }
      if (score > bestScore) {
        bestScore = score;
        best = FirstAidHit.fromJson(passage);
      }
    }
    // At least one exact curated term must match; otherwise fail closed.
    return bestScore == 0 ? null : best;
  }

  static bool _containsTerm(String text, String term) {
    if (term.isEmpty) return false;
    final expression = RegExp(
      '(?:^|[^a-z0-9])${RegExp.escape(term)}(?:\$|[^a-z0-9])',
    );
    if (expression.hasMatch(text)) return true;
    if (term.length < 5 || term.contains(' ')) return false;
    return RegExp(r'[a-z]+')
        .allMatches(text)
        .any((match) => match[0]!.startsWith(term));
  }

  static String _userAuthoredContext(String context) {
    final userLabels = RegExp(
      r'^(?:Earlier user detail|User|You):\s*(.*)$',
      multiLine: true,
    );
    final userMessages = userLabels
        .allMatches(context)
        .map((match) => match.group(1) ?? '')
        .where((message) => message.trim().isNotEmpty)
        .toList(growable: false);
    // Unlabelled context is supported for direct library callers and tests.
    return userMessages.isEmpty ? context : userMessages.join('\n');
  }

  static double _termWeight(String term) {
    const genericTerms = {'emergency', 'first aid', 'water', 'help'};
    if (genericTerms.contains(term)) return 0.1;
    return 1.0 + (term.length / 30.0) + (term.split(' ').length / 4.0);
  }

  // Resolve common keyword collisions toward the explicitly named condition.
  static double _explicitTopicBoost(String question, String passageId) {
    if (passageId == 'electrical-injury' &&
        _mentionsElectricalInjury(question)) {
      return 40;
    }
    final mentionsChemical =
        _containsTerm(question, 'chemical') ||
        _containsTerm(question, 'bleach') ||
        _containsTerm(question, 'acid') ||
        _containsTerm(question, 'cleaner') ||
        _containsTerm(question, 'cleaning product');
    if (mentionsChemical &&
        passageId == 'chemical-eye-splash' &&
        (_containsTerm(question, 'eye') || _containsTerm(question, 'eyes'))) {
      return 40;
    }
    if (mentionsChemical &&
        passageId == 'chemical-skin-exposure' &&
        [
          'skin',
          'arm',
          'hand',
          'clothes',
          'clothing',
        ].any((term) => _containsTerm(question, term))) {
      return 40;
    }
    if (passageId == 'unresponsive-breathing' &&
        _containsTerm(question, 'unresponsive') &&
        _containsTerm(question, 'breathing') &&
        !_containsTerm(question, 'gasping') &&
        !_containsTerm(question, 'not breathing')) {
      return 24;
    }
    final phrases = _topicPriorityPhrases[passageId];
    if (phrases == null) return 0;
    return phrases.any((phrase) => _containsTerm(question, phrase)) ? 24 : 0;
  }

  static const _topicPriorityPhrases = <String, List<String>>{
    'nosebleed': ['nosebleed', 'nose bleeding', 'bleeding nose', 'epistaxis'],
    'heat-stroke': ['heat stroke', 'heatstroke'],
    'heat-exhaustion': ['heat exhaustion', 'heat cramps'],
    'soft-tissue-injury': ['sprain', 'strain', 'soft tissue injury'],
    'ankle-fracture': ['ankle fracture', 'possible fracture', 'broken ankle'],
    'internal-bleeding': ['internal bleeding', 'hidden bleeding'],
    'chest-injury': ['chest injury', 'rib injury', 'chest trauma'],
    'abdominal-injury': ['abdominal injury', 'stomach trauma'],
    'heart-attack': ['heart attack', 'chest pressure'],
    'opioid-overdose': [
      'opioid overdose',
      'naloxone',
      'narcan',
      'fentanyl overdose',
    ],
    'chemical-eye-splash': [
      'chemical in eye',
      'chemical splash in eye',
      'chemical splashed in eye',
      'eye splash',
      'bleach in eye',
      'cleaner in eye',
    ],
    'chemical-skin-exposure': [
      'chemical on skin',
      'chemical burn skin',
      'chemical exposure on skin',
      'chemical spilled on skin',
      'acid on skin',
      'chemical on clothes',
    ],
    'nonchemical-eye-injury': [
      'dust in eye',
      'foreign body eye',
      'object stuck in eye',
      'something in eye',
      'eye foreign body',
    ],
    'animal-bite': ['dog bite', 'cat bite', 'human bite', 'animal bite'],
    'insect-bite-sting': ['insect bite', 'bee sting', 'wasp sting'],
    'unresponsive-breathing': [
      'unresponsive but breathing',
      'unconscious breathing',
      'recovery position',
      'not waking but breathing',
      'breathing casualty',
    ],
  };

  static String _normalize(String value) => value.toLowerCase();

  static bool _isFirstAidIntent(String value) {
    final normalized = _normalize(value);
    if (_mentionsChemicalExposure(normalized)) return true;
    if (_mentionsElectricalInjury(normalized)) return true;
    return _highRiskTerms.any(
      (term) => _containsTerm(normalized, _normalize(term)),
    );
  }

  static bool _mentionsChemicalExposure(String value) {
    final substance =
        _containsTerm(value, 'chemical') ||
        _containsTerm(value, 'cleaner') ||
        _containsTerm(value, 'cleaning product') ||
        _containsTerm(value, 'bleach') ||
        _containsTerm(value, 'acid');
    final exposureSite = [
      'eye',
      'eyes',
      'skin',
      'arm',
      'hand',
      'clothes',
      'clothing',
    ].any((term) => _containsTerm(value, term));
    return substance && exposureSite;
  }

  static bool _mentionsElectricalInjury(String value) {
    if (_containsTerm(value, 'electric shock') ||
        _containsTerm(value, 'electrical injury') ||
        _containsTerm(value, 'electrocution') ||
        _containsTerm(value, 'electrocuted')) {
      return true;
    }
    final electricalHazard =
        _containsTerm(value, 'electrical source') ||
        _containsTerm(value, 'live power line') ||
        _containsTerm(value, 'downed power line') ||
        _containsTerm(value, 'high-voltage');
    final personAtRisk =
        _containsTerm(value, 'person') ||
        _containsTerm(value, 'someone') ||
        _containsTerm(value, 'worker') ||
        _containsTerm(value, 'touching') ||
        _containsTerm(value, 'contact');
    return electricalHazard && personAtRisk;
  }

  static const _highRiskTerms = <String>[
    'first aid',
    'emergency',
    'unresponsive',
    'not breathing',
    'gasping',
    'breathing difficulty',
    'trouble breathing',
    'throat swelling',
    'swelling',
    'after eating',
    'injured',
    'injury',
    'hurt',
    'medical emergency',
    'cpr',
    'aed',
    'pain',
    'ill',
    'sick',
    'symptom',
    'wound',
    'fracture',
    'broken bone',
    'sprain',
    'twisted ankle',
    'twisted an ankle',
    'twist an ankle',
    'twists an ankle',
    'ankle injury',
    'heart attack',
    'chest pain',
    'asthma attack',
    'drowning',
    'electric shock',
    'bleeding',
    'blood',
    'wound',
    'tourniquet',
    'choking',
    'choke',
    'cannot speak or breathe',
    'cannot breathe effectively',
    'burn',
    'burns',
    'scald',
    'hot water',
    'hot liquid',
    'hot oil',
    'steam',
    'steam burn',
    'anaphylaxis',
    'allergic reaction',
    'allergy',
    'swollen tongue',
    'poison',
    'poisoning',
    'swallowed',
    'ingested',
    'chemical exposure',
    'overdose',
    'snakebite',
    'snake bite',
    'bitten by a snake',
    'snake bit me',
    'venomous snake',
    'appendicitis',
    'heat stroke',
    'heatstroke',
    'heat exposure',
    'heat illness',
    'heat exhaustion',
    'very hot',
    'hypothermia',
    'cold exposure',
    'shivering',
    'frostbite',
    'stroke',
    'face drooping',
    'arm weakness',
    'slurred speech',
    'drooping',
    'speech is slurred',
    'seizure',
    'convulsion',
    'epilepsy',
    'shock',
    'faint',
    'fainted',
    'passed out',
    'syncope',
    'head injury',
    'concussion',
    'chemical in eye',
    'eye splash',
    'bleach in eye',
    'eye injury',
    'dust in eye',
    'something in eye',
    'foreign body eye',
    'nosebleed',
    'nose bleed',
    'frostbite',
    'hypoglycemia',
    'hypoglycaemia',
    'hyperglycemia',
    'hyperglycaemia',
    'low blood sugar',
    'high blood sugar',
    'diabetic hypo',
    'dka',
    'soft tissue injury',
    'strain',
    'cut',
    'scrape',
    'wound infection',
    'tetanus',
    'dental injury',
    'knocked out tooth',
    'tooth knocked out',
    'foreign body eye',
    'dog bite',
    'cat bite',
    'animal bite',
    'bee sting',
    'wasp sting',
    'insect bite',
    'chemical on skin',
    'chemical burn skin',
    'acid on skin',
    'internal bleeding',
    'chest injury',
    'rib injury',
    'abdominal injury',
    'stomach trauma',
    'heat exhaustion',
    'heat cramps',
    'dehydration',
    'dehydrated',
    'dark urine',
    'not urinating',
    'baby fever',
    'child fever',
    'infant temperature',
    'opioid overdose',
    'naloxone',
    'narcan',
    'fentanyl overdose',
    'unresponsive but breathing',
    'unconscious breathing',
    'recovery position',
  ];

  static const _emergencyTerms = <String>[
    'separate raw meat',
    'thaw frozen meat',
    'refrigerate leftovers',
    'reheat leftovers',
    'store drinking water',
    'brush teeth during a water advisory',
    'food hand hygiene',
    'water source',
    'water safety',
    'make water safe',
    'find water',
    'can i drink',
    'drink river water',
    'drink rainwater',
    'collect rainwater',
    'water advisory',
    'boil water',
    'unsafe tap water',
    'water contamination',
    'water contaminated by fuel',
    'gasoline in water',
    'safe drinking water',
    'safe to drink',
    'filter water',
    'water filter',
    'purify water',
    'floodwater',
    'flood water',
    'flooded well',
    'private well',
    'handwashing emergency',
    'wash hands disaster',
    'floodwater wound',
    'evacuation order',
    'evacuate now',
    'shelter in place',
    'shelter-in-place',
    'rising water',
    'flash flood',
    'flood shelter',
    'cross flood water',
    'flooded road',
    'lightning shelter',
    'thunderstorm outside',
    'hear thunder',
    'campsite hazards',
    'dead tree campsite',
    'generator indoors',
    'generator in the garage',
    'generator in garage',
    'generator is running in the garage',
    'generator garage',
    'carbon monoxide',
    'camp stove indoors',
    'grill indoors',
    'power outage food',
    'power outage',
    'refrigerator outage',
    'freezer outage',
    'food floodwater',
    'emergency food supply',
    'safe cooking temperature',
    'food thermometer',
    'emergency communication plan',
    'out of area contact',
    'network congested',
    'emergency alerts',
    'official hazard alert',
    'lost hiking',
    'lost outdoors',
    'lost on trail',
    'cannot find trail',
    'what tell rescue',
    'rescue location',
    'gps coordinates',
    'stay put lost',
    'map compass hiking',
    'closed trail',
    'route closure',
    'unexploded ordnance',
    'suspicious object after conflict',
    'shell found',
    'old grenade',
    'landmine',
    'mine in field',
    'war debris',
    'firewood emergency',
    'start a fire outside',
    'cooking fire',
  ];

  static const _followUpTerms = <String>[
    'what now',
    'what next',
    'how long',
    'how much',
    'can i',
    'should i',
    'what if',
    'they',
    'them',
    'it',
    'then',
    'after that',
    'and if',
    'more',
    'given that',
    'warning sign',
    'safe first step',
    'what should i tell',
    'what common action',
    'while waiting',
    'what should happen',
    'what can a',
    'what should i do',
    'what actions should i avoid',
    'what should i look for',
  ];
}
