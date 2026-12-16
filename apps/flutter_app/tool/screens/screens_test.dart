// Phone-size screenshots of the main screens for design review:
//   flutter test tool/screens --update-goldens
// Pictures land in tool/screens/out/ (not committed). Real fonts are
// loaded from the Mac so text renders (tests use a box font otherwise).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speaking_coach/app/router.dart';
import 'package:speaking_coach/domain/conversation/session_enums.dart';
import 'package:speaking_coach/domain/feedback/feedback.dart';
import 'package:speaking_coach/domain/sessions/session_records.dart';
import 'package:speaking_coach/domain/settings/settings_store.dart';

import '../../test/helpers/app_harness.dart';
import '../../test/helpers/fakes.dart';

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> loadFonts() async {
  const sdk = '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts';
  // Tests have no font fallback: one face with Latin and Hangul stands in
  // for the platform font (Roboto + Noto Sans KR on Android).
  await _font('Roboto', [
    '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
  ]);
  await _font('MaterialIcons', ['$sdk/MaterialIcons-Regular.otf']);
}

void main() {
  setUpAll(loadFonts);

  Future<Harness> phone(WidgetTester tester, {Harness? h}) async {
    final harness = h ?? Harness();
    await harness.boot(tester);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    await settle(tester);
    return harness;
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await settle(tester);
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('out/$name.png'),
    );
  }

  Future<int> seeded(Harness h) async {
    final id = await h.repo.start(
      const SessionSetup(topic: 'Weekend plans'),
      h.now,
    );
    final coach = await h.repo.addTurn(
      id,
      TurnRecord(
        speaker: Speaker.assistant,
        text: 'Hi! What did you do last weekend?',
        startedAt: h.now,
      ),
    );
    final turn = await h.repo.addTurn(
      id,
      TurnRecord(
        speaker: Speaker.user,
        text: 'I go to the park with my friend and we play badminton.',
        startedAt: h.now.add(const Duration(seconds: 5)),
        speechMs: 4200,
      ),
    );
    await h.repo.finish(
      id,
      status: SessionStatus.completed,
      endedAt: h.now.add(const Duration(minutes: 6)),
    );
    await h.repo.saveFeedback(
      id,
      FeedbackResult(
        strengths: const ['Kept the conversation going'],
        corrections: [
          Correction(
            turnId: turn,
            original: 'I go to the park with my friend',
            suggested: 'I went to the park with my friend',
            explanationKo: '지난 주말 일은 과거형으로 말해요.',
            severity: Severity.high,
            practicePrompt: 'What did you do after that?',
            category: ErrorCategory.grammar,
          ),
        ],
        expressions: const [
          Expression('That reminds me of', meaningKo: '그러고 보니'),
        ],
        nextTopic: 'Favourite sports',
      ),
      h.now,
    );
    expect(coach, isNotNull);
    return id;
  }

  testWidgets('home, empty', (tester) async {
    await phone(tester);
    await shot(tester, 'home_empty');
  });

  testWidgets('home, with data', (tester) async {
    final h = Harness(
      settings: MemorySettings({
        SettingKeys.onboardingDone: 'true',
        SettingKeys.learnerLevel: 'l3',
        SettingKeys.dailyGoalMinutes: '15',
      }),
    );
    await seeded(h);
    await phone(tester, h: h);
    await shot(tester, 'home_data');
  });

  testWidgets('setup', (tester) async {
    await phone(tester);
    await tester.tap(find.text('대화 시작').first);
    await shot(tester, 'setup');
  });

  testWidgets('conversation', (tester) async {
    await phone(tester);
    await tester.tap(find.text('대화 시작').first);
    await settle(tester);
    final start = find.widgetWithText(FilledButton, '대화 시작');
    for (var i = 0; i < 10 && start.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await settle(tester);
    }
    await tester.ensureVisible(start);
    await tester.tap(start);
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'I like hiking a lot.');
    await tester.tap(find.widgetWithText(FilledButton, '보내기'));
    await shot(tester, 'conversation');
  });

  testWidgets('result', (tester) async {
    final h = Harness();
    final id = await seeded(h);
    await phone(tester, h: h);
    h.container(tester).read(routerProvider).go(AppRoutes.result(id));
    await shot(tester, 'result');
  });

  testWidgets('settings', (tester) async {
    await phone(tester);
    await tester.tap(find.byTooltip('설정'));
    await shot(tester, 'settings');
  });

  testWidgets('settings, whole page', (tester) async {
    await phone(tester);
    // Tall enough to show every group at once.
    tester.view.physicalSize = const Size(1170, 3 * 3300);
    await tester.tap(find.byTooltip('설정'));
    await shot(tester, 'settings_full');
  });

  testWidgets('onboarding', (tester) async {
    await phone(tester, h: Harness(settings: MemorySettings({})));
    await shot(tester, 'onboarding');
  });
}
