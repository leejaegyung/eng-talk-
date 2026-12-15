/// How fast the coach speaks, relative to the voice's normal pace
/// (settings `voice.rate`).
const speechRates = [0.8, 0.9, 1.0, 1.1, 1.2];

/// The "slower" action, relative to the chosen pace.
const slowFactor = 0.76;

double parseSpeechRate(String? value) {
  final rate = double.tryParse(value ?? '');
  return speechRates.contains(rate) ? rate! : 1.0;
}
