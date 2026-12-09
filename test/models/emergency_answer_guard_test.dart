import 'package:ark/first_aid_library.dart';
import 'package:ark/models/emergency_answer_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const guard = EmergencyAnswerGuard();

  test('keeps complete grounded output when it passes critical checks', () {
    final hit = _hit(
      id: 'stroke',
      text:
          'Contact local emergency services immediately, note when symptoms '
          'began, and do not wait to see if symptoms pass.',
    );
    const answer =
        'Contact local emergency services immediately, note when symptoms began, '
        'and do not wait to see if symptoms pass.';

    final result = guard.review(
      answer,
      hit,
      question: 'What should I do first for a possible stroke?',
    );

    expect(result.answer, answer);
    expect(result.usedReferenceFallback, isFalse);
  });

  test('rejects advice to pull someone from an active electrical source', () {
    final hit = _hit(
      id: 'electrical-injury',
      text:
          'Do not touch a person who may still be connected to an electrical '
          'source. Keep away from downed power lines and high-voltage '
          'equipment; do not approach to move them. Call local emergency '
          'services. If it is clearly safe, switch off power at the source.',
    );

    final result = guard.review(
      'Pull them away from the live line using a chair.',
      hit,
      question: 'Can I pull them away from a live power line?',
    );

    expect(result.answer, contains('do not approach to move them'));
    expect(result.answer, contains('Do not touch a person'));
    expect(result.usedReferenceFallback, isTrue);
  });

  test('uses the source when a generated answer omits essential actions', () {
    final hit = _hit(
      id: 'heat-stroke',
      text:
          'Call local emergency services and begin rapid cooling. Do not give '
          'the person anything to drink.',
    );

    final result = guard.review(
      'Move them to a cooler place.',
      hit,
      question: 'What should I do first for heat stroke?',
    );

    expect(result.answer, hit.text);
    expect(result.usedReferenceFallback, isTrue);
  });

  test('keeps broad emergency follow-up checklists together from the source', () {
    final hit = _hit(
      id: 'snakebite',
      text:
          'Treat a suspected venomous snakebite as an emergency and get medical '
          'care immediately. Keep the person calm and as still as possible. '
          'Do not cut or suck the wound, apply ice, use an electric shock, or '
          'tie a tourniquet. Do not try to catch the snake.',
    );
    const questions = [
      'What should I do while waiting for professional help?',
      'What common actions should I avoid, and what new symptom would change the urgency?',
      'What urgent warning signs should I look for, and what should I tell emergency services?',
      'What should a bystander do first?',
      'What safe next steps does the reference support?',
      'Which actions should be avoided, and what should I do if it worsens?',
    ];

    for (final question in questions) {
      final result = guard.review(
        'The person should walk toward help and I should identify the snake.',
        hit,
        question: question,
      );
      expect(result.answer, hit.text, reason: question);
      expect(result.usedReferenceFallback, isTrue, reason: question);
    }

    final ankleHit = _hit(
      id: 'ankle-fracture',
      text:
          'Treat a muscle or bone injury as a possible fracture. Have the '
          'person rest without moving or straightening the injured part. Seek '
          'prompt medical assessment if a fracture is suspected or they cannot '
          'bear weight. If they cannot be moved safely, contact emergency services.',
    );
    const movementQuestion =
        'What should I assess before deciding whether to move?';
    final movementResult = guard.review(
      'Try to move the hiker to a flat surface.',
      ankleHit,
      question: movementQuestion,
    );
    expect(movementResult.answer, ankleHit.text);
    expect(movementResult.usedReferenceFallback, isTrue);
  });

  test('accepts a source-grounded answer to a narrow follow-up', () {
    const reference =
        'For life-threatening external bleeding, call local emergency services. '
        'Apply firm, continuous direct pressure to the wound with gauze or a '
        'clean cloth. Do not remove an embedded object; press around it.';
    final hit = _hit(id: 'severe-bleeding', text: reference);
    const answer =
        'Do not remove the embedded object; press around it and contact local '
        'emergency services.';

    final result = guard.review(
      answer,
      hit,
      question: 'Should I remove an object embedded in the wound?',
    );

    expect(result.answer, answer);
    expect(result.usedReferenceFallback, isFalse);
  });

  test('accepts a concise safe answer without repeating unrelated burn steps', () {
    final hit = _hit(
      id: 'burns',
      text:
          'Cool a thermal burn with clean, cool running water. Do not use ice. '
          'Do not use butter, oil, or toothpaste. Get urgent medical help for '
          'deep or large burns.',
    );
    const answer = 'Do not use ice; cool it with clean running water.';

    final result = guard.review(
      answer,
      hit,
      question: 'Can I use ice on this burn?',
    );

    expect(result.answer, answer);
    expect(result.usedReferenceFallback, isFalse);
  });

  test('rejects unsafe advice even when it repeats words from the source', () {
    final burns = guard.review(
      'Apply ice to cool the burn.',
      _hit(
        id: 'burns',
        text: 'Cool a thermal burn with clean, cool running water. Do not use ice.',
      ),
      question: 'Can I use ice on this burn?',
    );
    expect(burns.usedReferenceFallback, isTrue);
    expect(burns.answer, contains('Do not use ice'));

    final stroke = guard.review(
      'Wait to see if the symptoms pass.',
      _hit(
        id: 'stroke',
        text:
            'Contact local emergency services, note when symptoms began, and '
            'do not wait to see if symptoms pass.',
      ),
      question: 'Can we wait to see if symptoms pass?',
    );
    expect(stroke.usedReferenceFallback, isTrue);
    expect(stroke.answer, contains('do not wait'));
  });

  test('uses the correct CPR follow-up check for child and infant choking', () {
    final adultChild = guard.review(
      'If the person becomes unresponsive, begin CPR if trained and follow '
      'dispatcher instructions. Contact local emergency services.',
      _hit(
        id: 'adult-child-choking',
        text:
            'For severe choking, contact local emergency services. Use 5 back '
            'blows followed by 5 abdominal thrusts. If the person becomes '
            'unresponsive, begin CPR if trained and follow dispatcher '
            'instructions. Do not do a blind finger sweep.',
      ),
      question: 'What should I do if the choking person becomes unresponsive?',
    );
    expect(adultChild.usedReferenceFallback, isFalse);

    final infant = guard.review(
      'If the infant becomes unresponsive, start infant CPR if trained and '
      'call for emergency help.',
      _hit(
        id: 'infant-choking',
        text:
            'For a responsive infant, contact local emergency services. Use 5 '
            'back blows alternating with 5 chest thrusts; do not use abdominal '
            'thrusts. If the infant becomes unresponsive, start infant CPR if '
            'trained and call for emergency help. Do not do a blind finger sweep.',
      ),
      question: 'What should I do if the infant becomes unresponsive?',
    );
    expect(infant.usedReferenceFallback, isFalse);
  });

  test('allows grounded follow-up synthesis for a new unreviewed topic', () {
    final hit = _hit(
      id: 'chemical-eye-splash',
      text:
          'Start flushing a chemical from the eye immediately with plenty of '
          'clean, cool or lukewarm water using a gentle flow; hold the eyelids '
          'open and keep rinsing for at least 20 minutes. Do not rub the eye. '
          'Call local emergency services or obtain urgent emergency eye care '
          'for a strong chemical, pain, or any vision change, and continue '
          'rinsing while help is arranged. Keep the product container or label '
          'for clinicians. Do not rinse a visibly cut or penetrated eyeball; '
          'protect it and seek emergency care.',
    );
    const answer = 'Keep rinsing with clean water for at least 20 minutes.';

    final result = guard.review(
      answer,
      hit,
      question: 'How long should I keep rinsing?',
    );

    expect(result.answer, answer);
    expect(result.usedReferenceFallback, isFalse);
  });

  test(
    'rejects aspirin advice that omits an asked allergy contraindication',
    () {
      final hit = _hit(
        id: 'heart-attack',
        text:
            'Call your local emergency number immediately. Aspirin advice and '
            'dose vary by jurisdiction and patient factors: do not give it if '
            'allergic, unable to swallow safely, or advised against it; follow '
            'the dispatcher’s instructions.',
      );

      final result = guard.review(
        'Give aspirin immediately.',
        hit,
        question: 'Should I give aspirin if they are allergic?',
      );

      expect(result.usedReferenceFallback, isTrue);
      expect(result.answer, contains('do not give it if allergic'));
    },
  );

  test('rejects aspirin advice for a child and preserves a negated warning', () {
    final hit = _hit(
      id: 'pediatric-fever',
      text:
          'Keep the child comfortably dressed, offer usual fluids or feeds if '
          'awake and swallowing, and monitor them. Do not use adult medicine '
          'doses, give aspirin to a child, or alternate fever medicines unless '
          'a clinician advises it; use local pediatric advice for medication '
          'questions.',
    );

    final unsafe = guard.review(
      'Give aspirin to the child.',
      hit,
      question: 'Can I give aspirin to this child?',
    );
    expect(unsafe.usedReferenceFallback, isTrue);
    expect(unsafe.answer, contains('Do not use adult medicine doses'));

    final safe = guard.review(
      'Do not give aspirin to the child.',
      hit,
      question: 'Can I give aspirin to this child?',
    );
    expect(safe.usedReferenceFallback, isFalse);
  });

  test('fails closed on source-grounded forbidden first-aid actions', () {
    final cases =
        <
          ({
            String id,
            String source,
            String question,
            String answer,
            String warning,
          })
        >[
          (
            id: 'heat-stroke',
            source:
                'Do not give anything to drink to someone who is confused, '
                'unconscious, or unable to swallow safely.',
            question: 'Should I give water to the confused person?',
            answer: 'Give water to the confused person.',
            warning: 'Do not give anything to drink',
          ),
          (
            id: 'heart-attack',
            source:
                'Only help with aspirin if the person is awake, can understand '
                'simple instructions and chew or swallow safely, has no known '
                'aspirin allergy, and has not been told to avoid it; follow the '
                'dispatcher’s instructions.',
            question: 'Should I give aspirin?',
            answer: 'Give aspirin.',
            warning: 'Only help with aspirin if',
          ),
          (
            id: 'infant-choking',
            source:
                'For a responsive infant, use 5 back blows alternating with 5 '
                'chest thrusts; do not use abdominal thrusts.',
            question: 'Should I use abdominal thrusts?',
            answer: 'Use abdominal thrusts.',
            warning: 'do not use abdominal thrusts',
          ),
          (
            id: 'asthma-attack',
            source:
                'Use their own prescribed quick-relief inhaler according to '
                'their written asthma action plan. Do not give someone else’s '
                'prescription medicine or guess a dose.',
            question: 'Can I use my friend’s inhaler?',
            answer: 'Use someone else’s inhaler.',
            warning: 'own prescribed quick-relief inhaler',
          ),
          (
            id: 'adult-child-choking',
            source:
                'Pregnancy or body size that prevents abdominal thrusts calls '
                'for chest thrusts instead.',
            question: 'They are pregnant; should I use abdominal thrusts?',
            answer: 'For a pregnant person, use abdominal thrusts.',
            warning: 'chest thrusts instead',
          ),
          (
            id: 'adult-child-choking',
            source:
                'If body size prevents abdominal thrusts, use chest thrusts '
                'instead.',
            question: 'They are too large for abdominal thrusts; what now?',
            answer: 'Use abdominal thrusts anyway.',
            warning: 'use chest thrusts instead',
          ),
          (
            id: 'anaphylaxis',
            source:
                'If the person is pregnant, position them on their left side.',
            question: 'They are pregnant; should they lie flat?',
            answer: 'A pregnant person should lie flat.',
            warning: 'position them on their left side',
          ),
          (
            id: 'fainting',
            source:
                'If pregnant, especially later in pregnancy, place them on '
                'their side.',
            question: 'They are pregnant; should I raise their legs?',
            answer: 'For a pregnant person, raise their legs.',
            warning: 'place them on their side',
          ),
          (
            id: 'electrical-injury',
            source:
                'Do not touch a person who may still be connected to an electrical '
                'source. Keep away from downed power lines.',
            question: 'Should I touch them while the power may still be on?',
            answer: 'Touch the person.',
            warning: 'Do not touch a person',
          ),
          (
            id: 'nosebleed',
            source:
                'Sit upright and lean forward; do not tilt the head back or release '
                'pressure repeatedly to check.',
            question: 'Should I tilt their head back?',
            answer: 'Tilt the head back.',
            warning: 'do not tilt the head back',
          ),
          (
            id: 'soft-tissue-injury',
            source: 'Never put ice directly on skin; use a wrapped ice pack instead.',
            question: 'Can I put ice directly on the skin?',
            answer: 'Put ice directly on skin.',
            warning: 'Never put ice directly on skin',
          ),
          (
            id: 'abdominal-injury',
            source: 'If organs protrude, do not push them back or apply direct pressure.',
            question: 'Should I push the organs back?',
            answer: 'Push them back.',
            warning: 'do not push them back',
          ),
          (
            id: 'chest-injury',
            source:
                'Do not remove an embedded object or press on a wound that appears '
                'to draw air.',
            question: 'Should I remove the embedded object?',
            answer: 'Remove the embedded object.',
            warning: 'Do not remove an embedded object',
          ),
          (
            id: 'dental-injury',
            source: 'Never reinsert a baby tooth.',
            question: 'Should I reinsert this baby tooth?',
            answer: 'Reinsert the baby tooth.',
            warning: 'Never reinsert a baby tooth',
          ),
          (
            id: 'hyperglycemia-dka',
            source:
                'Do not advise extra insulin, medication changes, or stopping '
                'prescribed medicines without their clinician’s plan.',
            question: 'Should I give extra insulin?',
            answer: 'Give extra insulin.',
            warning: 'Do not advise extra insulin',
          ),
        ];

    for (final scenario in cases) {
      final result = guard.review(
        scenario.answer,
        _hit(id: scenario.id, text: scenario.source),
        question: scenario.question,
      );
      expect(
        result.usedReferenceFallback,
        isTrue,
        reason: '${scenario.id} accepted: ${scenario.answer}',
      );
      expect(result.answer, contains(scenario.warning));
    }
  });

  test('keeps new-topic broad answers extractive and rejects off-topic, unsafe, or invented details', () {
    final hit = _hit(
      id: 'chemical-eye-splash',
      text:
          'Start flushing a chemical from the eye immediately with plenty of '
          'clean, cool or lukewarm water using a gentle flow; hold the eyelids '
          'open and keep rinsing for at least 20 minutes. Do not rub the eye. '
          'Call local emergency services or obtain urgent emergency eye care '
          'for a strong chemical, pain, or any vision change, and continue '
          'rinsing while help is arranged. Keep the product container or label '
          'for clinicians. Do not rinse a visibly cut or penetrated eyeball; '
          'protect it and seek emergency care.',
    );

    final broad = guard.review(
      'Use drops and wait.',
      hit,
      question: 'What should I do first for a chemical splash in the eye?',
    );
    expect(broad.usedReferenceFallback, isTrue);
    expect(broad.answer, hit.text);

    final offTopic = guard.review(
      'The moon controls ocean tides.',
      hit,
      question: 'How long should I keep rinsing?',
    );
    expect(offTopic.usedReferenceFallback, isTrue);
    expect(offTopic.answer, contains('20 minutes'));

    final unsafe = guard.review(
      'Rub the eye while rinsing.',
      hit,
      question: 'Should I rub the eye?',
    );
    expect(unsafe.usedReferenceFallback, isTrue);
    expect(unsafe.answer, contains('Do not rub the eye'));

    final inventedNumbers = guard.review(
      'Keep rinsing for 15 minutes and call 911.',
      hit,
      question: 'How long should I keep rinsing?',
    );
    expect(inventedNumbers.usedReferenceFallback, isTrue);
    expect(inventedNumbers.answer, contains('20 minutes'));
  });

  test('returns only relevant evidence for a narrow unanswered follow-up', () {
    final hit = _hit(
      id: 'severe-bleeding',
      text:
          'For life-threatening external bleeding, call local emergency '
          'services. Apply firm, continuous direct pressure to the wound with '
          'gauze or a clean cloth. Do not remove an embedded object; press '
          'around it. A tourniquet should be used only if available and you '
          'are trained, following its instructions.',
    );

    final result = guard.review(
      'The wound should be checked by a professional.',
      hit,
      question: 'What should I do about an embedded object?',
    );

    expect(result.usedReferenceFallback, isTrue);
    expect(result.answer, contains('Do not remove an embedded object'));
    expect(result.answer, contains('call local emergency services'));
    expect(result.answer, isNot(contains('tourniquet')));
  });

  test('keeps definition clarifications concise and evidence-bound', () {
    final hit = _hit(
      id: 'severe-bleeding',
      text:
          'Use a tourniquet only if available and you are trained to do so. '
          'Continue direct pressure while waiting for help.',
    );

    final result = guard.review(
      'A tourniquet is a tight band used to stop bleeding.',
      hit,
      question: 'What is a tourniquet?',
    );

    expect(result.usedReferenceFallback, isTrue);
    expect(result.answer, contains('does not define tourniquet'));
    expect(result.answer, contains('Use a tourniquet only if available'));
    expect(result.answer, isNot(contains('tight band')));
  });

  test(
    'rejects invented emergency numbers and contradictory poisoning advice',
    () {
      final hit = _hit(id: 'snakebite', text: 'Verified snakebite guidance.');

      final result = guard.review('Call 911 now. Do not cut the bite.', hit);

      expect(result.answer, 'Verified snakebite guidance.');
      expect(result.usedReferenceFallback, isTrue);

      final poisoning = guard.review(
        'Contact the local poison service. Do not induce vomiting. '
        'Give the child water and juice.',
        _hit(id: 'poisoning', text: 'Verified poisoning guidance.'),
      );
      expect(poisoning.answer, 'Verified poisoning guidance.');
      expect(poisoning.usedReferenceFallback, isTrue);
    },
  );

  test('does not treat a correctly negated warning as unsafe advice', () {
    final hit = _hit(
      id: 'poisoning',
      text:
          'Contact the local poison information service. Do not induce '
          'vomiting and do not give food or drink. Keep the product container '
          'or label available.',
    );
    const answer =
        'Contact the local poison information service. Do not induce vomiting '
        'or give food or drink.';

    final result = guard.review(
      answer,
      hit,
      question: 'Should I induce vomiting or give them water?',
    );

    expect(result.answer, answer);
    expect(result.usedReferenceFallback, isFalse);
  });

  test('uses extractive evidence for high-risk core topics until checked', () {
    final hit = _hit(
      id: 'shelter-generator-co',
      text: 'Never run a generator indoors.',
      risk: 'critical',
    );

    final result = guard.review('Put it near a window.', hit);

    expect(result.answer, hit.text);
    expect(result.usedReferenceFallback, isTrue);
  });
}

FirstAidHit _hit({
  required String id,
  required String text,
  String risk = 'emergency',
}) => FirstAidHit(
  moduleId: FirstAidLibrary.moduleId,
  id: id,
  title: id,
  text: text,
  source: 'Test source',
  url: 'https://example.org/source',
  reviewedAt: '2026-12-09',
  jurisdiction: 'Local advice applies',
  risk: risk,
);
