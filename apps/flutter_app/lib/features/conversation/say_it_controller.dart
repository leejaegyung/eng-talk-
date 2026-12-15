import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../domain/learning/phrase_coach.dart';
import '../../domain/providers/provider_failure.dart';

final class SayItState {
  const SayItState({
    this.busy = false,
    this.options,
    this.failure,
    this.unusable = false,
  });

  final bool busy;
  final List<PhraseOption>? options;
  final ProviderFailure? failure;

  /// The AI replied, but not with usable sentences.
  final bool unusable;
}

/// "How do I say this in English?" during a conversation (user request
/// 2026-12-15): Korean in, one or two natural English sentences out.
final sayItProvider = NotifierProvider.autoDispose<SayItController, SayItState>(
  SayItController.new,
);

class SayItController extends Notifier<SayItState> {
  @override
  SayItState build() => const SayItState();

  Future<void> ask(String korean, {String? context}) async {
    final text = korean.trim();
    if (text.isEmpty || state.busy) return;
    state = const SayItState(busy: true);
    try {
      final model = await ref.read(aiModelSelectorProvider)();
      final options = await PhraseCoach(ref.read(aiLlmProvider))
          .sayInEnglish(model: model, korean: text, context: context);
      if (!ref.mounted) return;
      state = options == null
          ? const SayItState(unusable: true)
          : SayItState(options: options);
    } on ProviderException catch (e) {
      if (ref.mounted) state = SayItState(failure: e.failure);
    }
  }

  Future<void> play(String en) async {
    final voice = ref.read(speechOutputProvider);
    await voice.stop();
    await voice.speak(en);
  }
}
