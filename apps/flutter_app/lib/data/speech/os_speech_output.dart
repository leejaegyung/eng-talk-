import 'package:flutter_tts/flutter_tts.dart';

import '../../core/platform/platform_info.dart';
import '../../domain/audio/speech_io.dart';
import '../../domain/audio/speech_rate.dart';

/// [SpeechOutput] through the platform's built-in voices (free).
class OsSpeechOutput implements SpeechOutput {
  /// [rate]: the learner's pace (1.0 = the voice's normal), read per line.
  OsSpeechOutput({Future<double> Function()? rate})
    : _rate = rate ?? (() async => 1.0);

  final Future<double> Function() _rate;
  final FlutterTts _tts = FlutterTts();
  Future<void>? _setup;

  Future<void> _ensureSetup() => _setup ??= () async {
    await _tts.setLanguage('en-US');
    await _tts.awaitSpeakCompletion(true);
    if (PlatformInfo.isIOS) {
      // Shared with the recognizer: without this, replies after listening
      // play quietly through the earpiece, and Bluetooth is ignored.
      await _tts.setSharedInstance(true);
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playAndRecord,
        [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ],
      );
    }
  }();

  /// flutter_tts passes the value through as each platform reads it: 0.5
  /// is normal on Android (doubled), Apple and Windows, but the browser's
  /// Web Speech rate is 1.0 for normal (0.5 made the web app speak at half
  /// speed).
  static double platformRate(double pace, {required bool web}) =>
      web ? pace : 0.5 * pace;

  @override
  Future<void> speak(String text, {bool slow = false}) async {
    if (text.trim().isEmpty) return;
    await _ensureSetup();
    final pace = await _rate() * (slow ? slowFactor : 1.0);
    await _tts.setSpeechRate(platformRate(pace, web: PlatformInfo.isWeb));
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    await _tts.stop();
  }
}
