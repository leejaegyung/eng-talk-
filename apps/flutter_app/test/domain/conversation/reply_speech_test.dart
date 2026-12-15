import 'package:flutter_test/flutter_test.dart';
import 'package:speaking_coach/domain/conversation/reply_speech.dart';

List<String> feed(List<String> deltas) {
  final b = ReplySpeechBuffer();
  final parts = <String>[];
  for (final d in deltas) {
    b.add(d);
    for (var p = b.take(); p != null; p = b.take()) {
      parts.add(p);
    }
  }
  if (b.take(end: true) case final p?) parts.add(p);
  return parts;
}

void main() {
  test('a short reply is read in one go', () {
    expect(feed(['Nice', '! Where do', ' you hike?']), [
      'Nice! Where do you hike?',
    ]);
  });

  test('a long reply starts after its first full sentence', () {
    final b = ReplySpeechBuffer()..add('That sounds like a really fun weekend');
    expect(b.take(), isNull, reason: 'sentence not finished');
    b.add('. Badminton is great');
    expect(b.take(), 'That sounds like a really fun weekend.');
    expect(b.take(), isNull);
    b.add(' exercise. Who won?');
    expect(b.take(), 'Badminton is great exercise.');
    expect(b.take(end: true), 'Who won?');
    expect(b.take(end: true), isNull);
  });

  test('the first sentence goes at once; later ready ones go together', () {
    expect(
      feed([
        'I went to the park with my friends. ',
        'We played. It was fun. Did you go too?',
      ]),
      [
        'I went to the park with my friends.',
        'We played. It was fun.',
        'Did you go too?',
      ],
    );
  });

  test('abbreviations and decimals do not end a sentence', () {
    expect(
      feed(['I met Dr. Kim at 3.5 km from the station yesterday. ', 'Fun?']),
      ['I met Dr. Kim at 3.5 km from the station yesterday.', 'Fun?'],
    );
  });
}
