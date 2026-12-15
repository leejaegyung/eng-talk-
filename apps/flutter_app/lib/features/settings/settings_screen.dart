import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/gen/app_localizations.dart';
import '../../domain/audio/end_wait.dart';
import '../../domain/audio/speech_rate.dart';
import '../../domain/reminders/daily_reminder.dart';
import '../../domain/settings/settings_store.dart';
import '../common/failure_text.dart';
import '../common/goal_picker.dart';
import '../common/language_picker.dart';
import '../common/privacy_notice.dart';
import '../common/reminder_controller.dart';
import '../common/update_banner.dart';
import '../common/update_controller.dart';
import 'ai_choice_settings.dart';
import 'settings_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final s = ref.watch(settingsProvider);
    final ctrl = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);
    final update = ref.watch(updateProvider);
    final reminder = ref.watch(reminderProvider);
    final reminders = ref.read(reminderProvider.notifier);

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    final accountSubtitle = switch (s) {
      SettingsState(signedIn: null) ||
      SettingsState(busy: true) => l10n.settingsChecking,
      SettingsState(model: final m?) => l10n.settingsConnectedModel(m),
      SettingsState(signedIn: false) => l10n.settingsNotConnected,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            children: [
              section(l10n.settingsAiSection),
              ListTile(
                leading: const Icon(Icons.chat_bubble_outline),
                title: Text(l10n.settingsChatGpt),
                subtitle: accountSubtitle == null
                    ? null
                    : Text(accountSubtitle),
              ),
              if (s.failure case final f?)
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  child: ListTile(
                    leading: const Icon(Icons.error_outline),
                    title: Text(failureText(l10n, f)),
                    trailing: s.signedIn == true
                        ? TextButton(
                            onPressed: s.busy ? null : ctrl.checkConnection,
                            child: Text(l10n.settingsRetry),
                          )
                        : null,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: switch (s.signedIn) {
                    true => OutlinedButton(
                      onPressed: s.busy ? null : ctrl.signOut,
                      child: Text(l10n.settingsSignOut),
                    ),
                    false => FilledButton.icon(
                      onPressed: s.busy ? null : ctrl.signIn,
                      icon: const Icon(Icons.login),
                      label: Text(
                        s.busy
                            ? l10n.chatGptLabSigningIn
                            : l10n.chatGptLabSignIn,
                      ),
                    ),
                    null => const SizedBox.shrink(),
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  l10n.settingsApiKeyNote,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const AiChoiceSettings(),
              section(l10n.languageLabel),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: LanguagePicker(),
              ),
              section(l10n.settingsReviewSection),
              ListTile(
                leading: const Icon(Icons.repeat),
                title: Text(l10n.settingsReviewRepeats),
                subtitle: Text(l10n.settingsReviewRepeatsNote),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<int>(
                    segments: [
                      for (final n in reviewRepeatOptions)
                        ButtonSegment(
                          value: n,
                          label: Text(l10n.settingsRepeatTimes(n)),
                        ),
                    ],
                    selected: {s.reviewRepeats},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => ctrl.setReviewRepeats(v.single),
                  ),
                ),
              ),
              section(l10n.goalsTitle),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: GoalPicker(),
              ),
              section(l10n.settingsVoiceSection),
              SwitchListTile(
                secondary: const Icon(Icons.volume_up_outlined),
                title: Text(l10n.chatGptLabSpeakReplies),
                subtitle: Text(l10n.chatGptLabFreeVoiceNote),
                value: s.speakReplies,
                onChanged: ctrl.setSpeakReplies,
              ),
              ListTile(
                leading: const Icon(Icons.speed),
                title: Text(l10n.settingsSpeechRate),
                subtitle: Text(l10n.settingsSpeechRateNote),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in speechRates)
                        ChoiceChip(
                          label: Text(l10n.settingsSpeechRateValue('$r')),
                          selected: s.speechRate == r,
                          showCheckmark: false,
                          onSelected: (_) => ctrl.setSpeechRate(r),
                        ),
                    ],
                  ),
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.hearing),
                title: Text(l10n.settingsHandsFree),
                subtitle: Text(l10n.settingsHandsFreeNote),
                value: s.handsFree,
                onChanged: ctrl.setHandsFree,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.headphones),
                title: Text(l10n.settingsAutoBargeIn),
                subtitle: Text(l10n.settingsAutoBargeInNote),
                value: s.autoBargeIn,
                onChanged: s.handsFree ? ctrl.setAutoBargeIn : null,
              ),
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(l10n.settingsEndWait),
                subtitle: Text(l10n.settingsEndWaitNote),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<EndWait>(
                    segments: [
                      for (final w in EndWait.values)
                        ButtonSegment(
                          value: w,
                          label: Text(switch (w) {
                            EndWait.short => l10n.settingsEndWaitShort,
                            EndWait.normal => l10n.settingsEndWaitNormal,
                            EndWait.long => l10n.settingsEndWaitLong,
                          }),
                        ),
                    ],
                    selected: {s.endWait},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => ctrl.setEndWait(v.single),
                  ),
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.auto_awesome_outlined),
                title: Text(l10n.settingsInlineUpgrade),
                subtitle: Text(l10n.settingsInlineUpgradeNote),
                value: s.inlineUpgrade,
                onChanged: ctrl.setInlineUpgrade,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.edit_note),
                title: Text(l10n.settingsConfirmSpeech),
                subtitle: Text(l10n.settingsConfirmSpeechNote),
                value: s.confirmSpeech,
                onChanged: ctrl.setConfirmSpeech,
              ),
              section(l10n.reminderSection),
              if (!reminder.supported)
                ListTile(
                  leading: const Icon(Icons.notifications_off_outlined),
                  title: Text(l10n.reminderDaily),
                  subtitle: Text(l10n.reminderWebNote),
                  enabled: false,
                )
              else ...[
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_outlined),
                  title: Text(l10n.reminderDaily),
                  subtitle: Text(
                    reminder.denied
                        ? l10n.reminderDenied
                        : l10n.reminderDailyNote,
                  ),
                  value: reminder.on,
                  onChanged: (on) => reminders.setOn(
                    on,
                    title: l10n.reminderTitle,
                    body: l10n.reminderBody,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text(l10n.reminderTimeLabel),
                  enabled: reminder.on,
                  trailing: Text(
                    MaterialLocalizations.of(context).formatTimeOfDay(
                      TimeOfDay(
                        hour: reminder.time.hour,
                        minute: reminder.time.minute,
                      ),
                    ),
                    style: theme.textTheme.titleMedium,
                  ),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: reminder.time.hour,
                        minute: reminder.time.minute,
                      ),
                    );
                    if (picked == null) return;
                    await reminders.setTime(
                      ReminderTime(picked.hour, picked.minute),
                      title: l10n.reminderTitle,
                      body: l10n.reminderBody,
                    );
                  },
                ),
              ],
              section(l10n.settingsDataSection),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: Text(l10n.settingsExport),
                subtitle: Text(
                  s.exportedTo == null
                      ? l10n.settingsExportNote
                      : l10n.settingsExportedTo(s.exportedTo!),
                ),
                onTap: ctrl.exportData,
              ),
              ListTile(
                leading: const Icon(Icons.restore),
                title: Text(l10n.settingsRestore),
                subtitle: Text(switch (s) {
                  SettingsState(restoreFailed: true) =>
                    l10n.settingsRestoreFailed,
                  SettingsState(restored: final r?) => l10n.settingsRestored(
                    r.added,
                    r.skipped,
                  ),
                  _ => l10n.settingsRestoreNote,
                }),
                onTap: ctrl.restoreBackup,
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_forever_outlined,
                  color: theme.colorScheme.error,
                ),
                title: Text(l10n.settingsDeleteAll),
                subtitle: s.cleared ? Text(l10n.settingsDeleted) : null,
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      content: Text(l10n.settingsDeleteAllConfirm),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(l10n.cancel),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(l10n.historyDelete),
                        ),
                      ],
                    ),
                  );
                  if (ok ?? false) await ctrl.deleteAllData();
                },
              ),
              section(l10n.settingsInfoSection),
              ListTile(
                leading: const Icon(Icons.system_update_outlined),
                title: Text(l10n.settingsVersion),
                subtitle: Text(switch (update) {
                  UpdateState(current: null) => l10n.settingsVersionLocal,
                  UpdateState(check: UpdateCheck.upToDate, :final current?) =>
                    l10n.settingsUpToDate('$current'),
                  UpdateState(check: UpdateCheck.unknown, :final current?) =>
                    l10n.settingsUpdateUnknown('$current'),
                  UpdateState(:final current?) => '$current',
                }),
                trailing: update.current == null
                    ? null
                    : TextButton(
                        onPressed:
                            update.check == UpdateCheck.checking ||
                                update.applying
                            ? null
                            : ref.read(updateProvider.notifier).check,
                        child: Text(l10n.settingsCheckUpdate),
                      ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: UpdateBanner(ignoreDismiss: true),
              ),
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: Text(l10n.settingsPrivacy),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(l10n.settingsPrivacy),
                    content: const SingleChildScrollView(
                      child: PrivacyNotice(),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(l10n.settingsClose),
                      ),
                    ],
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.bug_report_outlined),
                title: Text(l10n.settingsDiagnostics),
                subtitle: Text(l10n.settingsDiagnosticsNote(s.errorCount)),
                onTap: ctrl.exportDiagnostics,
              ),
              if (s.errorCount > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 56),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: ctrl.clearErrors,
                      child: Text(l10n.settingsDiagnosticsClear),
                    ),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(l10n.settingsLicenses),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: l10n.appTitle,
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
