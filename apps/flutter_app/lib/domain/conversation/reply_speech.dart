/// Cuts a streaming reply into parts that can be read aloud before the
/// rest has arrived: whole sentences only, and the first part at least
/// [minFirstWords] long so a short reply is still read in one go.
final class ReplySpeechBuffer {
  ReplySpeechBuffer({this.minFirstWords = 6});

  final int minFirstWords;
  final _pending = StringBuffer();
  var _first = true;

  static const _abbreviations = [
    'Mr.',
    'Mrs.',
    'Ms.',
    'Dr.',
    'St.',
    'e.g.',
    'i.e.',
  ];

  /// A sentence end followed by a space: `.`, `!`, `?` (plus a closing
  /// quote or bracket).
  static final _boundary = RegExp(r'''[.!?]+["')\]]*\s''');

  void add(String delta) => _pending.write(delta);

  /// The next part to read, or null if none is ready. With [end] (the reply
  /// is complete) everything left.
  String? take({bool end = false}) {
    final text = _pending.toString();
    var cut = 0;
    if (end) {
      cut = text.length;
    } else {
      for (final m in _boundary.allMatches(text)) {
        final before = text.substring(0, m.start + 1);
        if (_abbreviations.any(before.endsWith)) continue;
        cut = m.end;
      }
      if (cut == 0) return null;
      if (_first && _words(text.substring(0, cut)) < minFirstWords) {
        return null;
      }
    }
    final part = text.substring(0, cut).trim();
    _pending
      ..clear()
      ..write(text.substring(cut));
    if (part.isEmpty) return null;
    _first = false;
    return part;
  }

  static int _words(String s) =>
      s.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}
