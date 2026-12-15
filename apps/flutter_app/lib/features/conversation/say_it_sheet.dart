import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/gen/app_localizations.dart';
import '../../domain/learning/phrase_coach.dart';
import '../common/failure_text.dart';
import 'say_it_controller.dart';

/// Bottom sheet: Korean in, English out. Pops with the sentence the
/// learner picked to answer with.
class SayItSheet extends ConsumerStatefulWidget {
  const SayItSheet({super.key, this.context});

  /// The coach's latest line, so the English fits the conversation.
  final String? context;

  @override
  ConsumerState<SayItSheet> createState() => _SayItSheetState();
}

class _SayItSheetState extends ConsumerState<SayItSheet> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _ask() => ref
      .read(sayItProvider.notifier)
      .ask(_input.text, context: widget.context);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final s = ref.watch(sayItProvider);
    final ctrl = ref.read(sayItProvider.notifier);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(l10n.sayItTitle, style: theme.textTheme.titleLarge),
            TextField(
              controller: _input,
              autofocus: true,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: l10n.sayItHint,
                helperText: l10n.sayItKeyboardMic,
                helperMaxLines: 2,
              ),
              onSubmitted: (_) => _ask(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: s.busy ? null : _ask,
                icon: s.busy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.translate),
                label: Text(l10n.sayItAsk),
              ),
            ),
            if (s.failure != null || s.unusable)
              Text(
                s.failure == null
                    ? l10n.sayItFailed
                    : failureText(l10n, s.failure!),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            for (final o in s.options ?? const <PhraseOption>[])
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(o.en, style: theme.textTheme.titleMedium),
                      if (o.noteKo case final note?)
                        Text(note, style: theme.textTheme.bodySmall),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => ctrl.play(o.en),
                            icon: const Icon(Icons.volume_up),
                            label: Text(l10n.shadowingListen),
                          ),
                          FilledButton.icon(
                            onPressed: () => Navigator.pop(context, o.en),
                            icon: const Icon(Icons.reply),
                            label: Text(l10n.sayItUse),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
