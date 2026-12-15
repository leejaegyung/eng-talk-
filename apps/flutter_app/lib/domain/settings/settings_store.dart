/// Small non-secret app preferences (spec §9.1 `app_settings`). Never holds
/// credentials — those go to CredentialVault (docs/security.md S1).
abstract interface class SettingsStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

abstract final class SettingKeys {
  static const onboardingDone = 'onboarding.done';

  /// 'ko', 'en' or 'system' (unset = system).
  static const appLanguage = 'app.language';

  /// Read AI replies aloud by default ('true'/'false'; unset = true).
  static const speakReplies = 'voice.speak_replies';

  /// Listen again automatically after each AI turn ('true'/'false';
  /// unset = true).
  static const handsFree = 'voice.hands_free';

  /// Put recognized speech in the input box to fix before sending
  /// ('true'/'false'; unset = false).
  static const confirmSpeech = 'voice.confirm_speech';
  static const endWait = 'voice.end_wait';
  static const speechRate = 'voice.rate';
  static const inlineUpgrade = 'coach.inline_upgrade';
  static const reminderOn = 'reminder.on';
  static const reminderTime = 'reminder.time';

  /// Speech recognizer: 'device' (default) or 'gemini' (recording sent to
  /// Gemini with the free key).
  static const speechEngine = 'voice.engine';

  /// Listen while the AI speaks and cut it off when the learner talks
  /// (earphones only; 'true'/'false'; unset = false).
  static const autoBargeIn = 'voice.auto_barge_in';

  /// [LearnerLevel] name; unset until the placement assessment (slice D).
  static const learnerLevel = 'learner.level';

  /// Times each review sentence is repeated: one of [reviewRepeatOptions]
  /// (unset = the first).
  static const reviewRepeats = 'review.repeats';

  /// [AiChoice] name; unset = ChatGPT.
  static const aiProvider = 'ai.provider';

  /// [LearningGoal] name; unset until chosen (onboarding or settings).
  static const learningGoal = 'learner.goal';

  /// Daily practice target in minutes; unset = no target.
  static const dailyGoalMinutes = 'learner.daily_minutes';
}

const reviewRepeatOptions = [5, 10];
