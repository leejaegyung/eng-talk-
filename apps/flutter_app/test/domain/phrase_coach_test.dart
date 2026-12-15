import 'package:flutter_test/flutter_test.dart';
import 'package:speaking_coach/domain/learning/phrase_coach.dart';
import 'package:speaking_coach/domain/providers/ai_provider.dart';

import '../helpers/fakes.dart';

void main() {
  test('say it in English: up to two options with notes', () async {
    final ai = FakeAi()
      ..reply = const [
        TextDelta(
          '{"options": [{"en": "I was too tired to cook.", '
          '"note_ko": "too ~ to: 너무 ~해서 못하다"}, '
          '{"en": "I was so tired I didn\'t cook."}, {"en": "Third."}]}',
        ),
      ];
    final real = await PhraseCoach(ai).sayInEnglish(
      model: 'm',
      korean: '너무 피곤해서 요리 못 했어',
      context: 'What did you have for dinner?',
    );
    expect(real!.map((o) => o.en), [
      'I was too tired to cook.',
      "I was so tired I didn't cook.",
    ]);
    expect(real.first.noteKo, contains('too ~ to'));
    final asked = ai.chats.single.last.content;
    expect(asked, contains('What did you have for dinner?'));
    expect(asked, contains('너무 피곤해서'));
  });

  test('upgrade: a better version, or nothing when it is fine', () async {
    final ai = FakeAi()
      ..reply = const [
        TextDelta(
          '```json\n{"ok": false, "better": "I went to the park.", '
          '"why_ko": "지난 일은 과거형"}\n```',
        ),
      ];
    final up = await PhraseCoach(ai)
        .upgrade(model: 'm', sentence: 'I go to the park yesterday');
    expect(up!.better, 'I went to the park.');
    expect(up.whyKo, '지난 일은 과거형');

    ai.reply = const [TextDelta('{"ok": true}')];
    expect(
      await PhraseCoach(ai).upgrade(model: 'm', sentence: 'I like it.'),
      isNull,
    );
    ai.reply = const [TextDelta('{"ok": false, "better": "i like it"}')];
    expect(
      await PhraseCoach(ai).upgrade(model: 'm', sentence: 'I like it.'),
      isNull,
      reason: 'same words',
    );
  });

  test('invalid JSON gets one retry, then gives up', () async {
    final ai = FakeAi()..reply = const [TextDelta('Sure! Here you go.')];
    expect(
      await PhraseCoach(ai).sayInEnglish(model: 'm', korean: '안녕'),
      isNull,
    );
    expect(ai.chats, hasLength(2));
    expect(ai.chats.last.last.content, contains('only the JSON'));
  });
}
