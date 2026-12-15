import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/gen/app_localizations.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/platform/platform_info.dart';
import '../../domain/conversation/session_enums.dart';
import '../../domain/learning/learner_level.dart';
import '../common/goal_picker.dart';
import '../common/mode_text.dart';
import '../common/reminder_controller.dart';
import '../common/update_banner.dart';
import '../conversation/conversation_request.dart';
import '../setup/setup_controller.dart';
import 'home_controller.dart';

/// S03. Only recorded numbers are shown; speaking time is marked as an
/// estimate, and nothing is shown before there is data.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final data = ref.watch(homeProvider).value;
    // Today's practice decides whether today still gets a reminder.
    ref.listen(homeProvider, (_, next) {
      if (next.hasValue) {
        unawaited(
          ref
              .read(reminderProvider.notifier)
              .sync(title: l10n.reminderTitle, body: l10n.reminderBody),
        );
      }
    });

    String minSec(Duration d) =>
        l10n.resultMinSec(d.inMinutes, d.inSeconds % 60);

    final stats = data?.stats;
    // Numbers only, no decorative icons; nothing measured shows a dash.
    final tiles = stats == null
        ? const <(String, String)>[]
        : [
            (
              l10n.homeToday,
              stats.speechMeasured
                  ? minSec(stats.todaySpeech)
                  : l10n.homeNoData,
            ),
            (
              l10n.homeWeek,
              stats.speechMeasured ? minSec(stats.weekSpeech) : l10n.homeNoData,
            ),
            (l10n.homeStreak, l10n.homeStreakDays(stats.streakDays)),
            (
              l10n.homeCompleted,
              stats.completionRate == null
                  ? l10n.homeNoData
                  : l10n.homeCompletedValue(
                      stats.completed,
                      (stats.completionRate! * 100).round(),
                    ),
            ),
            (
              l10n.homeAvgAnswer,
              stats.avgAnswerWords == null
                  ? l10n.homeNoData
                  : l10n.homeAvgWords(stats.avgAnswerWords!.toStringAsFixed(1)),
            ),
          ];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: l10n.homeGrowth,
            onPressed: () => context.push(AppRoutes.growth),
            icon: const Icon(Icons.insights_outlined),
          ),
          IconButton(
            tooltip: l10n.homeHistory,
            onPressed: () => context.push(AppRoutes.history),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: l10n.homeSettings,
            onPressed: () => context.push(AppRoutes.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              const UpdateBanner(),
              if (data?.unfinished case final u?)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(
                          l10n.homeUnfinished,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          [
                            modeName(l10n, u.setup.mode),
                            ?u.setup.topic,
                            l10n.historyAnswers(u.userTurns),
                          ].join(' · '),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton(
                              onPressed: () {
                                ref
                                    .read(conversationRequestProvider.notifier)
                                    .open(ResumeSession(u.id));
                                context.push(AppRoutes.conversation);
                              },
                              child: Text(l10n.homeResume),
                            ),
                            OutlinedButton(
                              onPressed: () async {
                                await closeUnfinished(ref, u);
                                if (context.mounted) {
                                  await context.push(AppRoutes.result(u.id));
                                }
                              },
                              child: Text(l10n.homeCloseAndSee),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              _Hero(
                goalLine: switch ((
                  data?.goals.dailyMinutes,
                  data?.stats.todayPractice.inMinutes,
                )) {
                  (final goal?, final done?) when done >= goal =>
                    l10n.homeGoalDone,
                  (final goal?, final done?) => l10n.homeGoalProgress(
                    done,
                    goal,
                  ),
                  _ => null,
                },
                goalProgress: switch ((
                  data?.goals.dailyMinutes,
                  data?.stats.todayPractice,
                )) {
                  (final goal?, final done?) =>
                    (done.inSeconds / (goal * 60)).clamp(0.0, 1.0),
                  _ => null,
                },
                suggestion: switch (data?.goals.goal) {
                  final g? => l10n.homeSuggestedMode(
                    goalName(l10n, g),
                    modeName(l10n, g.mode),
                  ),
                  null => null,
                },
                headline: l10n.homeHeadline,
                button: l10n.homeStartButton,
                onStart: () => context.push(AppRoutes.setup),
                nextTopic: data?.nextTopic == null
                    ? null
                    : l10n.homeNextTopic(data!.nextTopic!),
                onNextTopic: () {
                  final setup = ref.read(setupProvider.notifier)
                    ..setMode(SessionMode.theme)
                    ..setTopic(data!.nextTopic!);
                  setup.start();
                  context.push(AppRoutes.conversation);
                },
              ),
              const SizedBox(height: 12),
              if (data != null && !data.placed)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(
                          l10n.homePlacementTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          l10n.homePlacementBody,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          // One filled button a screen: starting to talk.
                          child: OutlinedButton(
                            onPressed: () => context.push(AppRoutes.assessment),
                            child: Text(l10n.homePlacementStart),
                          ),
                        ),
                        const Divider(height: 24),
                        // Picking a level by hand also settles it (the test
                        // stays on home as "test my level again").
                        Text(
                          l10n.homePlacementPick,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final l in LearnerLevel.values)
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(56, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                ),
                                onPressed: () => ref
                                    .read(setupProvider.notifier)
                                    .setLevel(l),
                                child: Text(l.label),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              if (stats != null && stats.finished == 0 && stats.reviewsDue == 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    l10n.homeStatsEmpty,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else if (stats != null)
                Card(
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = constraints.maxWidth > 520 ? 3 : 2;
                            final width = constraints.maxWidth / columns;
                            return Wrap(
                              runSpacing: 16,
                              children: [
                                for (final (label, value) in tiles)
                                  SizedBox(
                                    width: width,
                                    child: _Stat(label: label, value: value),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                      const Divider(height: 24),
                      ListTile(
                        title: Text(l10n.homeReviews),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            Text(
                              l10n.homeReviewCount(stats.reviewsDue),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: stats.reviewsDue > 0
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        onTap: () => context.push(AppRoutes.review),
                      ),
                    ],
                  ),
                ),
              if (stats != null && stats.finished > 0) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.homeSpeechNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => context.push(AppRoutes.growth),
                  icon: const Icon(Icons.insights_outlined),
                  label: Text(l10n.homeGrowth),
                ),
              ),
              const SizedBox(height: 8),
              if (data?.placed ?? false)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => context.push(AppRoutes.assessment),
                    icon: const Icon(Icons.assignment_outlined),
                    label: Text(l10n.homePlacementAgain),
                  ),
                ),
              // Developer labs: debug builds only, and they need native
              // audio and files.
              if (!kReleaseMode && !PlatformInfo.isWeb)
                ExpansionTile(
                  title: Text(l10n.homeDevTools),
                  children: [
                    ListTile(
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text(l10n.homeChatGptLab),
                      onTap: () => context.push(AppRoutes.chatGptLab),
                    ),
                    ListTile(
                      leading: const Icon(Icons.graphic_eq),
                      title: Text(l10n.homeAudioLab),
                      onTap: () => context.push(AppRoutes.audioLab),
                    ),
                    ListTile(
                      leading: const Icon(Icons.record_voice_over),
                      title: Text(l10n.homeVoiceLab),
                      onTap: () => context.push(AppRoutes.voiceLab),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One recorded number with its label.
class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's block: the one main action, with the daily goal when set.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.goalLine,
    required this.goalProgress,
    required this.suggestion,
    required this.headline,
    required this.button,
    required this.onStart,
    required this.nextTopic,
    required this.onNextTopic,
  });

  /// Today's practice against the daily target; null without a target.
  final String? goalLine;
  final double? goalProgress;

  /// Mode suggested by the learning goal.
  final String? suggestion;
  final String headline;
  final String button;
  final VoidCallback onStart;
  final String? nextTopic;
  final VoidCallback onNextTopic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.primary,
        borderRadius: BorderRadius.circular(kRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            headline,
            style: theme.textTheme.headlineSmall?.copyWith(color: c.onPrimary),
          ),
          if (goalProgress case final progress?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  goalLine ?? '',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: c.onPrimary,
                  ),
                ),
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  color: c.onPrimary,
                  backgroundColor: c.onPrimary.withValues(alpha: .25),
                  borderRadius: BorderRadius.circular(3),
                ),
              ],
            ),
          if (suggestion case final text?)
            Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: c.onPrimary.withValues(alpha: .9),
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.onPrimary,
                  foregroundColor: c.primary,
                ),
                onPressed: onStart,
                icon: const Icon(Icons.mic),
                label: Text(button),
              ),
              if (nextTopic case final topic?)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: c.onPrimary),
                  onPressed: onNextTopic,
                  child: Text(topic),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
