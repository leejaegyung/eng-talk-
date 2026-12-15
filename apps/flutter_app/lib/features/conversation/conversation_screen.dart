import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/gen/app_localizations.dart';
import '../../app/router.dart';
import '../../domain/conversation/conversation_policy.dart';
import '../../domain/conversation/session_enums.dart';
import '../../domain/conversation/session_types.dart';
import '../../domain/learning/phrase_coach.dart';
import '../common/failure_text.dart';
import '../common/mode_text.dart';
import '../common/speech_problem.dart';
import 'conversation_controller.dart';
import 'say_it_sheet.dart';

/// S06. No scores or mistake counters here (spec §3.3).
class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({super.key});

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  final _input = TextEditingController();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Another app, or the screen locked: pause rather than keep the mic on.
    _lifecycle = AppLifecycleListener(
      onHide: () => ref.read(conversationProvider.notifier).appHidden(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text;
    _input.clear();
    await ref.read(conversationProvider.notifier).send(text);
  }

  /// "In English?": the picked sentence goes to the input box to send or
  /// to say out loud.
  Future<void> _sayIt() async {
    final coach = ref
        .read(conversationProvider)
        .turns
        .where((t) => t.speaker == Speaker.assistant)
        .lastOrNull
        ?.text;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SayItSheet(context: coach),
    );
    if (picked == null || !mounted) return;
    ref.read(conversationProvider.notifier).useDraft(picked);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).sayItReady)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = ref.watch(conversationProvider);
    final ctrl = ref.read(conversationProvider.notifier);
    final theme = Theme.of(context);

    // Ended and saved → result (S08).
    ref.listen(conversationProvider, (prev, next) {
      final id = next.sessionId;
      if (prev?.ended == false && next.ended && id != null) {
        context.pushReplacement(AppRoutes.result(id));
      }
      // Recognized speech to check before sending (P2-2).
      if (next.draft case final draft? when draft != prev?.draft) {
        _input.value = TextEditingValue(
          text: draft,
          selection: TextSelection.collapsed(offset: draft.length),
        );
      }
    });

    final Widget body;
    if (s.signedIn == false) {
      body = _Centered(
        children: [
          Text(l10n.conversationNeedsConnection),
          if (s.failure case final f?) Text(failureText(l10n, f)),
          FilledButton(
            onPressed: () => context.push(AppRoutes.settings),
            child: Text(l10n.conversationOpenSettings),
          ),
        ],
      );
    } else if (s.ended) {
      body = _Centered(
        children: [
          const CircularProgressIndicator(),
          Text(l10n.conversationSaving),
        ],
      );
    } else if (s.paused) {
      body = _Centered(
        children: [
          Icon(
            s.connectionLost ? Icons.wifi_off : Icons.pause_circle_outline,
            size: 56,
            color: theme.colorScheme.outline,
          ),
          Text(
            switch (s.pauseReason) {
              PauseReason.connectionLost => l10n.conversationConnectionLost,
              PauseReason.background => l10n.conversationPausedInBackground,
              _ => l10n.conversationPaused,
            },
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          if (s.connectionLost) ...[
            FilledButton(
              onPressed: ctrl.resume,
              child: Text(l10n.conversationReconnect),
            ),
            OutlinedButton(
              onPressed: ctrl.continueAsText,
              child: Text(l10n.conversationContinueText),
            ),
            TextButton(
              onPressed: ctrl.end,
              child: Text(l10n.conversationSaveAndEnd),
            ),
          ] else
            FilledButton(
              onPressed: ctrl.resume,
              child: Text(l10n.conversationResume),
            ),
        ],
      );
    } else {
      final status = switch (s.phase) {
        SessionPhase.userSpeaking =>
          s.partial.isEmpty ? l10n.conversationListening : s.partial,
        SessionPhase.processing => l10n.conversationThinking,
        SessionPhase.aiSpeaking => l10n.conversationAiSpeaking,
        SessionPhase.listening => l10n.conversationYourTurn,
        _ => l10n.conversationConnecting,
      };
      final canAct = s.learnerCanAct;
      body = Column(
        children: [
          Expanded(
            child: s.subtitles
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    reverse: true,
                    children: [
                      for (final t in s.turns.reversed)
                        _Line(turn: t, upgrade: s.upgrades[t.id]),
                    ],
                  )
                : _Centered(
                    children: [
                      Icon(
                        Icons.closed_caption_disabled_outlined,
                        size: 48,
                        color: theme.colorScheme.outline,
                      ),
                      Text(l10n.conversationSubtitlesHidden),
                    ],
                  ),
          ),
          if (s.failure case final f?)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(failureText(l10n, f)),
              ),
            ),
          if (s.speechUnavailable || s.speechIssue != null)
            SpeechProblem(
              unavailable: s.speechUnavailable,
              issue: s.speechIssue,
            ),
          if (s.hintSuggested)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.conversationHintSuggestion,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: switch (s.phase) {
                      SessionPhase.userSpeaking => theme.colorScheme.secondary,
                      SessionPhase.listening => theme.colorScheme.primary,
                      _ => theme.colorScheme.outline,
                    },
                  ),
                ),
                Flexible(
                  // Announced by screen readers as it changes.
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      status,
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Row(
              spacing: 8,
              children: [
                for (final (action, label, icon) in [
                  (
                    CoachAction.hint,
                    l10n.conversationHint,
                    Icons.lightbulb_outline,
                  ),
                  (CoachAction.repeat, l10n.conversationRepeat, Icons.replay),
                  (
                    CoachAction.slower,
                    l10n.conversationSlower,
                    Icons.slow_motion_video,
                  ),
                  (
                    CoachAction.correctLast,
                    l10n.conversationCorrect,
                    Icons.spellcheck,
                  ),
                  (
                    CoachAction.changeTopic,
                    l10n.conversationChangeTopic,
                    Icons.shuffle,
                  ),
                ])
                  ActionChip(
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    onPressed: canAct ? () => ctrl.act(action) : null,
                  ),
                ActionChip(
                  avatar: const Icon(Icons.translate, size: 18),
                  label: Text(l10n.conversationSayIt),
                  onPressed: s.ended ? null : _sayIt,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 64,
                  child: IconButton.filled(
                    iconSize: 30,
                    style: IconButton.styleFrom(
                      shape: const CircleBorder(),
                      backgroundColor: s.phase == SessionPhase.userSpeaking
                          ? theme.colorScheme.secondary
                          : theme.colorScheme.primary,
                      foregroundColor: Colors.white,
                    ),
                    tooltip: s.phase == SessionPhase.userSpeaking
                        ? l10n.a11yStopListening
                        : l10n.chatGptLabTalk,
                    onPressed: s.phase == SessionPhase.userSpeaking
                        ? ctrl.stopListening
                        : canAct
                        ? ctrl.talk
                        : null,
                    icon: Icon(
                      s.phase == SessionPhase.userSpeaking
                          ? Icons.stop
                          : Icons.mic,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _input,
                    enabled: canAct,
                    decoration: InputDecoration(
                      hintText: l10n.conversationInput,
                      helperText: s.draft == null
                          ? null
                          : l10n.conversationDraftHelp,
                      helperMaxLines: 2,
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 12),
                // Tonal: the mic stays the one strong control here.
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    foregroundColor: theme.colorScheme.onPrimaryContainer,
                  ),
                  onPressed: canAct ? _send : null,
                  child: Text(l10n.conversationSend),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final overTime = s.elapsed > s.setup.length;
    final live = s.active || s.paused;
    return Scaffold(
      appBar: AppBar(
        // The clock leads; the mode is a small line under it, so a phone's
        // bar of controls doesn't squeeze either to a single letter.
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (live)
              Text(
                _clock(s.elapsed),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: overTime ? theme.colorScheme.error : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            Text(
              l10n.conversationTitle(
                modeName(l10n, s.setup.mode),
                s.setup.level.label,
              ),
              overflow: TextOverflow.ellipsis,
              style: live
                  ? theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    )
                  : null,
            ),
          ],
        ),
        actions: [
          if (live) ...[
            if (s.active) ...[
              IconButton(
                tooltip: s.handsFree ? l10n.handsFreeOn : l10n.handsFreeOff,
                onPressed: () => ctrl.setHandsFree(!s.handsFree),
                icon: Icon(
                  s.handsFree ? Icons.hearing : Icons.hearing_disabled,
                ),
              ),
              IconButton(
                tooltip: s.subtitles
                    ? l10n.conversationHideSubtitles
                    : l10n.conversationShowSubtitles,
                onPressed: ctrl.toggleSubtitles,
                icon: Icon(
                  s.subtitles
                      ? Icons.closed_caption_outlined
                      : Icons.closed_caption_disabled_outlined,
                ),
              ),
              IconButton(
                tooltip: l10n.conversationPause,
                onPressed: ctrl.pause,
                icon: const Icon(Icons.pause),
              ),
            ],
            TextButton(onPressed: ctrl.end, child: Text(l10n.conversationEnd)),
          ],
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: body,
          ),
        ),
      ),
    );
  }

  static String _clock(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _Centered extends StatelessWidget {
  const _Centered({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: children,
      ),
    ),
  );
}

/// Large subtitles (spec §3.3). Quick-action lines are shown smaller.
class _Line extends StatelessWidget {
  const _Line({required this.turn, this.upgrade});

  final ConversationTurn turn;

  /// A more natural version of the learner's line, if any.
  final PhraseUpgrade? upgrade;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mine = turn.speaker == Speaker.user;
    // Screen readers hear who said it, not just the words.
    final line = Semantics(
      label: mine ? l10n.a11yYouSaid(turn.text) : l10n.a11yCoachSaid(turn.text),
      excludeSemantics: true,
      child: _bubble(theme, colors, mine),
    );
    final up = upgrade;
    if (up == null) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        line,
        Container(
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.only(bottom: 6, left: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.auto_fix_high,
                      size: 16,
                      color: colors.primary,
                    ),
                  ),
                  Flexible(
                    child: SelectableText(
                      l10n.conversationUpgrade(up.better),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (up.whyKo case final why?)
                Text(
                  why,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bubble(ThemeData theme, ColorScheme colors, bool mine) {
    if (turn.isRequest) {
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            turn.text,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontStyle: FontStyle.italic,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: mine ? colors.primary : colors.surface,
          border: mine ? null : Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(mine ? 20 : 4),
            bottomRight: Radius.circular(mine ? 4 : 20),
          ),
        ),
        child: SelectableText(
          turn.text,
          style: theme.textTheme.titleMedium?.copyWith(
            color: mine ? colors.onPrimary : colors.onSurface,
            fontWeight: FontWeight.w500,
            height: 1.4,
          ),
        ),
      ),
    );
  }
}
