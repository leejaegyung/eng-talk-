/// How long a silence after the learner's words ends their turn (settings):
/// shorter replies sooner, longer leaves room to think mid-sentence.
enum EndWait {
  short(Duration(milliseconds: 1500)),
  normal(Duration(milliseconds: 2500)),
  long(Duration(milliseconds: 3500));

  const EndWait(this.silence);

  final Duration silence;

  static EndWait parse(String? name) => values.asNameMap()[name] ?? normal;
}
