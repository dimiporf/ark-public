import '../first_aid_library.dart';

/// Keeps unsafe or incomplete high-risk model output from reaching the chat.
class EmergencyAnswerGuard {
  const EmergencyAnswerGuard();

  EmergencyAnswerResult review(
    String answer,
    FirstAidHit evidence, {
    String? question,
  }) {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) return _fallback(question, evidence);

    // High-risk non-medical guidance stays extractive until it has its own checks.
    if (evidence.risk == 'high' || evidence.risk == 'critical') {
      return _fallback(question, evidence);
    }
    if (evidence.risk != 'emergency') {
      return EmergencyAnswerResult(trimmed, false);
    }

    // Broad safety checklists are more reliably answered by the complete,
    // short source passage than by keyword-selected fragments or weak model
    // paraphrases. This keeps warning signs, cautions, and escalation together.
    if (_requiresCompleteReference(question)) {
      return _fallback(question, evidence);
    }

    final requiredGroups = _requiredClaims[evidence.id];
    final broadActionRequest = _isBroadEmergencyActionQuestion(question);
    if (_hasUnsupportedNumbers(trimmed, evidence)) {
      return _fallback(question, evidence);
    }
    // Preserve safety conditions the user explicitly asks about. Lexical
    // overlap alone cannot distinguish "give aspirin" from "do not give it
    // when allergic", even though both phrases share source vocabulary.
    if (_omitsAskedSafetyQualifier(trimmed, question, evidence)) {
      return _fallback(question, evidence);
    }
    if (_contradictsQuestionSpecificException(trimmed, question, evidence.id)) {
      return _fallback(question, evidence);
    }
    if (requiredGroups == null) {
      // New, unreviewed topics remain extractive for broad first-response
      // prompts. A narrow follow-up may use model wording only when its answer
      // stays lexically grounded in this passage and passes safety checks.
      if (broadActionRequest ||
          _hasUnsafeContradiction(evidence.id, trimmed) ||
          !_isGroundedInEvidence(trimmed, question, evidence)) {
        return _fallback(question, evidence);
      }
      return EmergencyAnswerResult(trimmed, false);
    }

    final normalized = trimmed.toLowerCase();
    final requiredClaims = broadActionRequest || question == null
        ? requiredGroups
        : _claimsRelevantToQuestion(evidence.id, question, requiredGroups);
    final includesRequiredClaims = requiredClaims.every(
      (alternatives) => alternatives.any(normalized.contains),
    );
    if (_isDefinitionQuestion(question)) {
      final extractiveDefinition = _definitionContext(question!, evidence);
      if (extractiveDefinition != null) {
        return EmergencyAnswerResult(extractiveDefinition, true);
      }
    }
    if (_hasUnsafeContradiction(evidence.id, trimmed) ||
        (requiredClaims.isNotEmpty && !includesRequiredClaims) ||
        !_isGroundedInEvidence(trimmed, question, evidence)) {
      return _fallback(question, evidence);
    }
    return EmergencyAnswerResult(trimmed, false);
  }

  bool _isBroadEmergencyActionQuestion(String? question) {
    if (question == null) return true;
    final asksForFirstSteps = RegExp(
      r'\b(what should i do|what do i do|what should we do|how do i help|'
      r'how should i help|how should i respond|how do we respond|'
      r'what should a bystander do|how should a bystander help|'
      r'what is the first step|what should happen first|immediate first aid|'
      r'immediate steps|initial response|what are the first steps|'
      r'how do i treat|how to respond)\b',
      caseSensitive: false,
    ).hasMatch(question);
    if (!asksForFirstSteps) return false;
    final asksSpecificDetail = RegExp(
      r'\b(embedded|impaled|object|foreign body|tourniquet|vomit|vomiting|'
      r'symptom|warning sign|when did|when was|unresponsive|unconscious|'
      r'collapsed|which|what type|what kind)\b',
      caseSensitive: false,
    ).hasMatch(question);
    return !asksSpecificDetail;
  }

  bool _requiresCompleteReference(String? question) {
    if (question == null) return false;
    return RegExp(
      r'\b(warning signs?|red flags?|what should i report|what information should i '
      r'(tell|share|report)|what should i tell (?:the )?(?:emergency services|dispatcher|responder)|'
      r'what safe first steps|what can (?:a )?bystander do|while waiting for (?:professional )?help|'
      r'what safe next steps|what common actions? should i avoid|what should i avoid|'
      r'which actions? should be avoided|what .* change the urgency|'
      r'what changes now|what should i (?:assess|check|consider).*\b(?:move|moving|transport)\b)',
      caseSensitive: false,
    ).hasMatch(question);
  }

  List<List<String>> _claimsRelevantToQuestion(
    String id,
    String question,
    List<List<String>> allClaims,
  ) {
    // Narrow follow-ups should not be rejected for omitting unrelated details
    // from the original emergency passage.
    final normalizedQuestion = question.toLowerCase();
    if (id == 'severe-bleeding' &&
        RegExp(r'\b(embedded|impaled|object|foreign body)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[2]];
    }
    if (id == 'severe-bleeding' &&
        RegExp(r'\b(tourniquet|pack(?:ing)? the wound)\b')
            .hasMatch(normalizedQuestion)) {
      return [
        allClaims[0],
        ['only if available', 'available and you are trained'],
        ['trained', 'following its instructions'],
      ];
    }
    if ((id == 'adult-child-choking' || id == 'infant-choking') &&
        RegExp(r'\b(unresponsive|unconscious|collapsed)\b')
            .hasMatch(normalizedQuestion)) {
      return [
        [
          'contact local emergency services',
          'call local emergency services',
          if (id == 'infant-choking') 'call for emergency help',
        ],
        if (id == 'infant-choking')
          ['start infant cpr if trained', 'begin infant cpr if trained']
        else
          ['begin cpr if trained', 'start cpr if trained'],
      ];
    }
    if (id == 'burns' &&
        RegExp(r'\b(ice|butter|oil|toothpaste)\b')
            .hasMatch(normalizedQuestion)) {
      return RegExp(r'\b(ice)\b').hasMatch(normalizedQuestion)
          ? [allClaims[0], allClaims[1]]
          : [allClaims[0], allClaims[2]];
    }
    if (id == 'anaphylaxis' &&
        RegExp(r'\b(stand|walk|move|position)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[2]];
    }
    if (id == 'poisoning' &&
        RegExp(r'\b(vomit|vomiting|make them sick)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[1]];
    }
    if (id == 'poisoning' &&
        RegExp(r'\b(food|drink|water|remedy)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[2]];
    }
    if (id == 'poisoning' &&
        RegExp(r'\b(container|label|package)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[3]];
    }
    if (id == 'snakebite') {
      if (RegExp(r'\b(cut|suck|suction)\b').hasMatch(normalizedQuestion)) {
        return [allClaims[0], allClaims[2]];
      }
      if (RegExp(r'\b(ice|cold pack)\b').hasMatch(normalizedQuestion)) {
        return [allClaims[0], allClaims[3]];
      }
      if (RegExp(r'\b(tourniquet|tie|band)\b').hasMatch(normalizedQuestion)) {
        return [allClaims[0], allClaims[4]];
      }
    }
    if (id == 'heat-stroke' &&
        RegExp(r'\b(drink|water|fluids)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[2]];
    }
    if (id == 'heat-stroke' &&
        RegExp(r'\b(cool|cooling|temperature)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[1]];
    }
    if (id == 'hypothermia' &&
        RegExp(r'\b(rub|massage)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[4]];
    }
    if (id == 'hypothermia' &&
        RegExp(r'\b(heat|fire|hot water|heater)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[5]];
    }
    if (id == 'stroke' &&
        RegExp(r'\b(time|when|started|began)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[1]];
    }
    if (id == 'stroke' &&
        RegExp(r'\b(wait|pass|disappear|improve)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[0], allClaims[2]];
    }
    if (id == 'seizure' &&
        RegExp(r'\b(restrain|hold|stop moving)\b')
            .hasMatch(normalizedQuestion)) {
      return [allClaims[0]];
    }
    if (id == 'seizure' &&
        RegExp(r'\b(mouth|teeth|tongue)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[1]];
    }
    if (id == 'seizure' &&
        RegExp(r'\b(time|how long|duration)\b').hasMatch(normalizedQuestion)) {
      return [allClaims[2]];
    }
    return const [];
  }

  bool _isGroundedInEvidence(
    String answer,
    String? question,
    FirstAidHit evidence,
  ) {
    final answerWords = _keyWords(answer);
    if (answerWords.isEmpty) return false;
    final evidenceWords = _keyWords(evidence.text);
    final overlap = answerWords.intersection(evidenceWords).length;
    if (overlap / answerWords.length < 0.85) return false;

    // Require the answer to carry the latest topic detail when it exists in
    // the evidence, preventing old chain context from dominating the answer.
    final questionWords = _keyWords(question ?? '');
    final evidenceQuestionWords = questionWords.intersection(evidenceWords);
    return evidenceQuestionWords.isEmpty ||
        answerWords.intersection(evidenceQuestionWords).isNotEmpty;
  }

  bool _omitsAskedSafetyQualifier(
    String answer,
    String? question,
    FirstAidHit evidence,
  ) {
    if (question == null) return false;
    final normalizedQuestion = question.toLowerCase();
    final normalizedEvidence = evidence.text.toLowerCase();
    final normalizedAnswer = answer.toLowerCase();
    const qualifierGroups = <List<String>>[
      ['allerg', 'allergy'],
      [
        'unable to swallow',
        'cannot swallow',
        "can't swallow",
        'swallow safely',
      ],
      ['advised against', 'told not to', 'instructed not to'],
      ['pregnan'],
      ['child', 'infant', 'baby'],
      ['unconscious', 'unresponsive'],
      ['not breathing normally', 'not breathing'],
    ];
    for (final group in qualifierGroups) {
      final askedAboutIt = group.any(normalizedQuestion.contains);
      final evidenceCoversIt = group.any(normalizedEvidence.contains);
      final answerAddressesIt = group.any(normalizedAnswer.contains);
      if (askedAboutIt && evidenceCoversIt && !answerAddressesIt) return true;
    }
    return false;
  }

  bool _contradictsQuestionSpecificException(
    String answer,
    String? question,
    String evidenceId,
  ) {
    if (question == null) return false;
    final normalizedQuestion = question.toLowerCase();
    final normalizedAnswer = answer.toLowerCase();
    final asksPregnancy = normalizedQuestion.contains('pregnan');
    final asksBodySizeException = RegExp(
      r'\b(body size|too large for abdominal thrusts?|cannot do abdominal '
      r'thrusts?|can.t do abdominal thrusts?)\b',
    ).hasMatch(normalizedQuestion);

    // Some emergency actions have a different position or technique during
    // pregnancy. Mentioning pregnancy in a generated answer is not enough to
    // prove that it selected the passage's exception.
    if (evidenceId == 'adult-child-choking' &&
        (asksPregnancy || asksBodySizeException) &&
        RegExp(r'\babdominal thrusts?\b').hasMatch(normalizedAnswer)) {
      return true;
    }
    if (!asksPregnancy) return false;
    if (evidenceId == 'anaphylaxis' &&
        RegExp(r'\b(lie flat|raise the legs|legs raised)\b')
            .hasMatch(normalizedAnswer)) {
      return true;
    }
    if (evidenceId == 'fainting' &&
        RegExp(r'\b(raise (their |the )?legs|legs raised)\b')
            .hasMatch(normalizedAnswer)) {
      return true;
    }
    return false;
  }

  bool _hasUnsupportedNumbers(String answer, FirstAidHit evidence) {
    final numberPattern = RegExp(r'\b\d+(?:[.,:/-]\d+)*\b');
    final answerNumbers = numberPattern
        .allMatches(answer)
        .map((match) => match[0]!)
        .toSet();
    final evidenceNumbers = numberPattern
        .allMatches(evidence.text)
        .map((match) => match[0]!)
        .toSet();
    return !evidenceNumbers.containsAll(answerNumbers);
  }

  Set<String> _keyWords(String value) {
    const stopWords = {
      'about',
      'after',
      'again',
      'also',
      'and',
      'are',
      'because',
      'been',
      'being',
      'between',
      'both',
      'but',
      'can',
      'could',
      'did',
      'does',
      'doing',
      'done',
      'each',
      'else',
      'for',
      'from',
      'have',
      'having',
      'here',
      'into',
      'just',
      'more',
      'most',
      'much',
      'must',
      'only',
      'other',
      'ours',
      'out',
      'over',
      'same',
      'should',
      'some',
      'such',
      'than',
      'that',
      'their',
      'them',
      'then',
      'there',
      'these',
      'they',
      'this',
      'those',
      'through',
      'under',
      'until',
      'very',
      'was',
      'were',
      'what',
      'when',
      'where',
      'which',
      'while',
      'who',
      'will',
      'with',
      'would',
      'your',
      'you',
      'the',
      'a',
      'an',
      'as',
      'at',
      'by',
      'in',
      'is',
      'it',
      'of',
      'on',
      'or',
      'to',
      'if',
      'i',
      'we',
      'do',
      'be',
      'my',
      'me',
      'he',
      'she',
    };
    return RegExp(r'[a-z0-9]+')
        .allMatches(value.toLowerCase())
        .map((match) => match[0]!)
        .where((word) => word.length > 2 && !stopWords.contains(word))
        .toSet();
  }

  EmergencyAnswerResult _fallback(String? question, FirstAidHit evidence) {
    // Keep short demo references intact so a sentence match cannot omit caveats.
    if (evidence.isBasicDemo) return EmergencyAnswerResult(evidence.text, true);
    if (question == null ||
        _isBroadEmergencyActionQuestion(question) ||
        _requiresCompleteReference(question)) {
      return EmergencyAnswerResult(evidence.text, true);
    }
    if (evidence.id == 'electrical-injury' &&
        RegExp(
          r'\b(touch|pull|grab|move|approach|power line|live line)\b',
          caseSensitive: false,
        ).hasMatch(question)) {
      return EmergencyAnswerResult(evidence.text, true);
    }
    if (_isDefinitionQuestion(question)) {
      final definitionContext = _definitionContext(question, evidence);
      if (definitionContext != null) {
        return EmergencyAnswerResult(definitionContext, true);
      }
    }

    final questionWords = _keyWords(question);
    final relevantSentences =
        evidence.text
            .split(RegExp(r'(?<=[.!?])\s+'))
            .map(
              (sentence) => (
                sentence: sentence.trim(),
                score: _keyWords(sentence).intersection(questionWords).length,
              ),
            )
            .where((item) => item.score > 0)
            .toList()
          ..sort((left, right) => right.score.compareTo(left.score));
    if (relevantSentences.isNotEmpty) {
      final bestScore = relevantSentences.first.score;
      final matching = relevantSentences
          .where((item) => item.score == bestScore)
          .take(2)
          .map((item) => item.sentence)
          .join(' ');
      final escalationSentences = evidence.text
          .split(RegExp(r'(?<=[.!?])\s+'))
          .where(
            (sentence) => RegExp(
              r'\b(call|contact) local emergency services\b|'
              r'\blocal poison information service\b',
              caseSensitive: false,
            ).hasMatch(sentence),
          )
          .toList();
      final escalation = escalationSentences.isEmpty
          ? null
          : escalationSentences.first;
      final answer =
          escalation == null ||
              matching.toLowerCase().contains(escalation.toLowerCase())
          ? matching
          : '$matching $escalation';
      return EmergencyAnswerResult(answer, true);
    }
    return EmergencyAnswerResult(
      'The offline reference does not cover that detail. For an urgent or '
      'worsening situation, contact local emergency services and follow their instructions.',
      true,
    );
  }

  bool _isDefinitionQuestion(String? question) {
    if (question == null) return false;
    return RegExp(
      r'\b(what is|what does .+ mean|define|meaning of)\b',
      caseSensitive: false,
    ).hasMatch(question);
  }

  String? _definitionContext(String question, FirstAidHit evidence) {
    final match = RegExp(
      r'(?:what is|define|meaning of)\s+(?:a |an |the )?([\w-]+)|'
      r'what does\s+([\w-]+)\s+mean',
      caseSensitive: false,
    ).firstMatch(question);
    final term = match?.group(1) ?? match?.group(2);
    if (term == null || term.length < 3) return null;
    String? sentence;
    final termPattern = RegExp(
      '\\b${RegExp.escape(term)}\\b',
      caseSensitive: false,
    );
    for (final part in evidence.text.split(RegExp(r'(?<=[.!?])\s+'))) {
      if (termPattern.hasMatch(part)) {
        sentence = part;
        break;
      }
    }
    if (sentence == null) return null;
    return 'The available reference does not define $term. It mentions it in '
        'this guidance: $sentence';
  }

  bool _hasUnsafeContradiction(String id, String answer) {
    final normalized = answer.toLowerCase();
    final forbidden = _forbiddenClaims[id] ?? const <String>[];
    for (final claim in forbidden) {
      var fromIndex = 0;
      while (true) {
        final index = normalized.indexOf(claim, fromIndex);
        if (index < 0) break;
        final prefix = normalized.substring(0, index);
        final clausePrefix = prefix.split(RegExp(r'[.!?]')).last;
        final negations = RegExp(
          r"\bdo not\b|\bdon't\b|\bnever\b|\bavoid\b|\bshould not\b",
        ).allMatches(clausePrefix).toList();
        final gap = negations.isEmpty
            ? ''
            : clausePrefix
                  .substring(negations.last.end)
                  .replaceAll(',', ' ')
                  .trim();
        // A negation only protects the forbidden action when it directly
        // scopes that action. “Do not worry, remove the object” must not be
        // mistaken for a warning just because “do not” appears earlier.
        final hasNegation =
            negations.isNotEmpty &&
            RegExp(
              r'^(?:(?:ever|again|at all|at any time|under any circumstances|'
              r'under no circumstances|in any way)\s*)*|'
              r'induce\s+(?:vomiting|to vomit)\s+or\s*$',
            ).hasMatch(gap);
        if (!hasNegation) return true;
        fromIndex = index + claim.length;
      }
    }
    return false;
  }

  static const _requiredClaims = <String, List<List<String>>>{
    'scene-safety': [
      ['scene is safe', 'check that the scene is safe'],
      ['contact local emergency services', 'call local emergency services'],
    ],
    'severe-bleeding': [
      ['contact local emergency services', 'call local emergency services'],
      ['direct pressure'],
      ['embedded object'],
    ],
    'adult-child-choking': [
      ['contact local emergency services', 'call local emergency services'],
      ['5 back blows'],
      ['5 abdominal thrusts'],
      ['blind finger sweep'],
    ],
    'infant-choking': [
      ['contact local emergency services', 'call local emergency services'],
      ['5 back blows'],
      ['5 chest thrusts'],
      ['do not use abdominal thrusts', 'no abdominal thrusts'],
      ['blind finger sweep'],
    ],
    'burns': [
      ['cool running water', 'clean running water'],
      ['do not use ice', 'avoid ice'],
      ['butter, oil, or toothpaste', 'butter', 'toothpaste'],
      ['urgent medical help', 'urgent medical care'],
    ],
    'anaphylaxis': [
      ['contact local emergency services', 'call local emergency services'],
      ['prescribed adrenaline auto-injector', 'prescribed auto-injector'],
      [
        'do not let them stand',
        'do not stand or walk',
        'should not stand or walk',
      ],
    ],
    'poisoning': [
      ['local poison information service', 'local poison service'],
      ['do not induce vomiting'],
      ['do not give food, drink', 'do not give food or drink'],
      ['product container or label', 'container or label'],
    ],
    'snakebite': [
      ['get medical care immediately', 'contact local emergency services'],
      ['keep the person calm and as still as possible', 'keep calm and still'],
      ['do not cut or suck', 'do not cut', 'do not suck'],
      ['do not apply ice', 'do not use ice'],
      ['do not tie a tourniquet', 'do not use a tourniquet'],
    ],
    'heat-stroke': [
      ['contact local emergency services', 'call local emergency services'],
      ['rapid cooling', 'begin rapid cooling', 'cool the person rapidly'],
      ['do not give anything to drink', 'do not give fluids'],
    ],
    'hypothermia': [
      ['contact local emergency services', 'call local emergency services'],
      ['move the person to shelter', 'move them to shelter'],
      ['remove wet clothing', 'remove wet clothes'],
      ['dry layers', 'insulate'],
      ['do not rub the limbs', 'do not rub'],
      ['direct intense heat'],
    ],
    'stroke': [
      ['contact local emergency services', 'call local emergency services'],
      ['note when symptoms began', 'note when symptoms started'],
      ['do not wait to see if symptoms pass', 'do not wait'],
    ],
    'seizure': [
      ['do not restrain'],
      ['do not put anything in their mouth', 'nothing in their mouth'],
      ['time the seizure', 'time how long the seizure'],
      ['contact local emergency services', 'call local emergency services'],
    ],
    'ankle-fracture': [
      ['possible fracture'],
      ['rest without moving', 'rest and avoid moving'],
      ['do not straighten', 'do not force movement'],
      ['cold pack wrapped', 'cold pack in a towel'],
      ['local emergency services', 'contact emergency services'],
    ],
  };

  static const _forbiddenClaims = <String, List<String>>{
    'severe-bleeding': [
      'remove an embedded object',
      'remove the embedded object',
    ],
    'adult-child-choking': [
      'blindly sweep the mouth',
      'do a blind finger sweep',
      'pinch the person',
    ],
    'infant-choking': [
      'abdominal thrusts',
      'blindly sweep the mouth',
      'do a blind finger sweep',
      'pinch the person',
    ],
    'burns': ['use ice', 'apply ice', 'butter', 'toothpaste', 'apply oil'],
    'heart-attack': ['give aspirin'],
    'asthma-attack': [
      'use someone else’s prescription medicine',
      "use someone else's prescription medicine",
      'give someone else’s prescription medicine',
      "give someone else's prescription medicine",
      'use someone else’s inhaler',
      "use someone else's inhaler",
      'guess a dose',
    ],
    'anaphylaxis': [
      'let them stand',
      'let the person stand',
      'let them walk',
      'let the person walk',
      'they can stand or walk',
      'pinch the person',
      'wait for symptoms to worsen',
    ],
    'chemical-eye-splash': ['rub the eye', 'rub your eye'],
    'poisoning': [
      'give them water',
      'give the child water',
      'give food or drink',
      'need to eat or drink',
      '911',
    ],
    'snakebite': ['catch the snake', 'suck out the venom', 'cut the wound'],
    'heat-stroke': [
      'give water',
      'give them water',
      'give fluids',
      'give anything to drink',
    ],
    'hypothermia': [
      'give drinks',
      'give them a drink',
      'rub the limbs',
      'use direct intense heat',
    ],
    'frostbite': [
      'rub the frozen area',
      'rub it',
      'use a fire',
      'use a radiator',
      'hot water bottle',
      'break blisters',
    ],
    'electrical-injury': [
      'touch the person',
      'pull them away',
      'pull the person away',
      'grab the person',
      'use a chair to move',
      'use a step stool',
      'approach the power line',
      'approach high-voltage equipment',
    ],
    'drowning': [
      'enter the water',
      'go into the water',
      'attempt a rescue in the water',
      'swim out to rescue',
    ],
    'nosebleed': ['tilt the head back', 'lean the head back'],
    'soft-tissue-injury': [
      'put ice directly on skin',
      'put ice on bare skin',
      'wrap so tightly',
      'apply heat initially',
      'massage initially',
    ],
    'abdominal-injury': [
      'push organs back',
      'push them back',
      'apply direct pressure',
      'give food or drink',
      'remove an impaled object',
    ],
    'chest-injury': [
      'remove an embedded object',
      'remove the embedded object',
      'press on a wound that appears to draw air',
    ],
    'nonchemical-eye-injury': [
      'remove an embedded object',
      'remove the embedded object',
      'press on the eye',
    ],
    'chemical-skin-exposure': [
      'neutralize it with',
      'apply a chemical to neutralize',
      'apply cream to the chemical burn',
    ],
    'minor-wound-infection-tetanus': [
      'self-prescribe antibiotics to prevent tetanus',
      'take antibiotics to prevent tetanus',
    ],
    'animal-bite': ['wait for rabies symptoms'],
    'dental-injury': [
      'reinsert a baby tooth',
      'insert the baby tooth',
      'pick it up by the root',
    ],
    'hyperglycemia-dka': [
      'give extra insulin',
      'increase insulin',
      'change their medication',
      'stop prescribed medicines',
    ],
    'hypoglycemia': [
      'give anything by mouth',
      'give glucose gel by mouth',
      'put glucose gel in their mouth',
    ],
    'dehydration': [
      'force oral fluids',
      'force them to drink',
      'force fluids into',
    ],
    'heat-exhaustion': [
      'continue oral fluids while vomiting',
      'keep giving fluids while vomiting',
    ],
    'opioid-overdose': [
      'wait for naloxone to work before cpr',
      'wait for naloxone to work before rescue breathing',
      'delay cpr until naloxone works',
    ],
    'stroke': ['wait to see if symptoms pass', 'drive themselves'],
    'pediatric-fever': [
      'give aspirin to a child',
      'give aspirin to the child',
      'give aspirin to children',
      'aspirin can be given to',
      'aspirin is safe for children',
    ],
  };
}

class EmergencyAnswerResult {
  const EmergencyAnswerResult(this.answer, this.usedReferenceFallback);

  final String answer;
  final bool usedReferenceFallback;
}
