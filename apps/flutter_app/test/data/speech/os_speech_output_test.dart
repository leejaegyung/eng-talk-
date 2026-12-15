import 'package:flutter_test/flutter_test.dart';
import 'package:speaking_coach/data/speech/os_speech_output.dart';
import 'package:speaking_coach/domain/audio/speech_rate.dart';

void main() {
  test('normal pace is 1.0 in the browser and 0.5 on native voices', () {
    expect(OsSpeechOutput.platformRate(1.0, web: true), 1.0);
    expect(OsSpeechOutput.platformRate(1.0, web: false), 0.5);
    expect(OsSpeechOutput.platformRate(1.2, web: false), closeTo(0.6, 1e-9));
    expect(OsSpeechOutput.platformRate(0.8, web: true), 0.8);
  });

  test('saved pace: one of the offered values, else normal', () {
    expect(parseSpeechRate('1.2'), 1.2);
    expect(parseSpeechRate('0.8'), 0.8);
    expect(parseSpeechRate('3.0'), 1.0);
    expect(parseSpeechRate(null), 1.0);
  });
}
