import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/gen/app_localizations.dart';
import '../../domain/providers/ai_choice.dart';
import '../common/failure_text.dart';
import 'ai_choice_controller.dart';

/// Picks the coaching AI and manages the Gemini key (ADR-015).
class AiChoiceSettings extends ConsumerStatefulWidget {
  const AiChoiceSettings({super.key});

  @override
  ConsumerState<AiChoiceSettings> createState() => _AiChoiceState();
}

class _AiChoiceState extends ConsumerState<AiChoiceSettings> {
  final _key = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _key.text;
    // The field is cleared right away; the key lives only in the vault.
    _key.clear();
    await ref.read(aiChoiceProvider.notifier).saveKey(key);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final s = ref.watch(aiChoiceProvider);
    final ctrl = ref.read(aiChoiceProvider.notifier);
    final small = theme.textTheme.bodySmall;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(l10n.aiChoiceLabel, style: theme.textTheme.titleSmall),
          SegmentedButton<AiChoice>(
            segments: [
              ButtonSegment(
                value: AiChoice.chatGpt,
                label: Text(l10n.aiChoiceChatGpt),
              ),
              ButtonSegment(
                value: AiChoice.gemini,
                label: Text(l10n.aiChoiceGemini),
              ),
            ],
            selected: {s.choice},
            showSelectedIcon: false,
            onSelectionChanged: (v) => ctrl.choose(v.single),
          ),
          if (s.choice == AiChoice.gemini) ...[
            Text(l10n.geminiFreeTier, style: small),
            if (s.hasKey == false) Text(l10n.geminiChosenNoKey, style: small),
          ],
          const SizedBox(height: 4),
          Text(l10n.speechEngineLabel, style: theme.textTheme.titleSmall),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(l10n.speechEngineDevice)),
              ButtonSegment(value: true, label: Text(l10n.speechEngineGemini)),
            ],
            selected: {s.geminiSpeech},
            showSelectedIcon: false,
            onSelectionChanged: (v) => ctrl.setGeminiSpeech(v.single),
          ),
          if (s.geminiSpeech) ...[
            Text(l10n.speechEngineGeminiNote, style: small),
            if (s.hasKey == false)
              Text(l10n.speechEngineNeedsKey, style: small),
          ],
          if (s.needsKey || s.hasKey == true) ...[
            switch (s) {
              AiChoiceState(busy: true) => Text(l10n.settingsChecking),
              AiChoiceState(model: final m?) => Text(
                l10n.settingsConnectedModel(m),
              ),
              AiChoiceState(hasKey: false) => Text(l10n.geminiNoKey),
              _ => const SizedBox.shrink(),
            },
            if (s.failure case final f?)
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(failureText(l10n, f)),
                  trailing: TextButton(
                    onPressed: s.busy ? null : ctrl.check,
                    child: Text(l10n.settingsRetry),
                  ),
                ),
              ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _key,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(labelText: l10n.geminiKeyLabel),
                    onSubmitted: (_) => _save(),
                  ),
                ),
                FilledButton(
                  onPressed: s.busy ? null : _save,
                  child: Text(l10n.geminiKeySave),
                ),
              ],
            ),
            Text(l10n.geminiKeyStored, style: small),
            if (s.hasKey == true)
              OutlinedButton(
                onPressed: s.busy ? null : ctrl.removeKey,
                child: Text(l10n.geminiKeyRemove),
              ),
          ],
        ],
      ),
    );
  }
}
