import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/net/http_client.dart';
import '../core/platform/platform_info.dart';
import '../data/audio/record_audio_input.dart';
import '../data/audio/temp_file_audio_output.dart';
import '../data/db/app_database.dart' show AppDatabase;
import '../data/diagnostics/file_error_journal.dart';
import '../data/export/file_backup_picker.dart';
import '../data/export/file_exporter.dart';
import '../data/export/web_exporter.dart';
import '../data/providers/chatgpt/chatgpt_auth.dart';
import '../data/providers/chatgpt/chatgpt_plan_client.dart';
import '../data/providers/chatgpt/provider_catalog.dart' as chatgpt;
import '../data/providers/gemini/gemini_client.dart';
import '../data/providers/gemini/provider_catalog.dart' as gemini;
import '../data/providers/openai/openai_client.dart';
import '../data/providers/openai/provider_catalog.dart';
import '../data/reminders/local_reminder_scheduler.dart';
import '../data/sessions/drift_session_repository.dart';
import '../data/settings/drift_settings_store.dart';
import '../data/speech/gemini_speech_input.dart';
import '../data/speech/os_speech_input.dart';
import '../data/speech/os_speech_output.dart';
import '../data/update/platform_updaters.dart';
import '../data/update/release_feeds.dart';
import '../data/vault/secure_storage_vault.dart';
import '../domain/audio/audio_io.dart';
import '../domain/audio/end_wait.dart';
import '../domain/audio/speech_io.dart';
import '../domain/audio/speech_rate.dart';
import '../domain/credentials/credential_vault.dart';
import '../domain/credentials/provider_account.dart';
import '../domain/diagnostics/error_journal.dart';
import '../domain/providers/ai_choice.dart';
import '../domain/providers/ai_provider.dart';
import '../domain/providers/provider_failure.dart';
import '../domain/reminders/daily_reminder.dart';
import '../domain/sessions/export.dart';
import '../domain/sessions/session_repository.dart';
import '../domain/settings/settings_store.dart';
import '../domain/update/app_update.dart';
import 'active_ai.dart';
import 'active_speech.dart';
import 'notifying_session_repository.dart';
import 'pasted_callback.dart';

// The only place where data implementations are bound to domain interfaces.
// Tests override these.

final credentialVaultProvider = Provider<CredentialVault>(
  (ref) => SecureStorageVault(),
);

/// Wall clock, overridable in tests.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open();
  ref.onDispose(db.close);
  return db;
});

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => DriftSettingsStore(ref.watch(appDatabaseProvider)),
);

final dataExporterProvider = Provider<DataExporter>(
  (ref) => PlatformInfo.isWeb ? WebExporter() : FileExporter(),
);

final backupPickerProvider = Provider<BackupPicker>(
  (ref) => FileBackupPicker(),
);

/// Uncaught errors, on the device only. main() overrides this with the
/// file journal opened at startup.
final errorJournalProvider = Provider<ErrorJournal>(
  (ref) => MemoryErrorJournal(),
);

Future<ErrorJournal> openErrorJournal() async {
  final dir = await getApplicationSupportDirectory();
  return FileErrorJournal(File('${dir.path}/errors.jsonl'));
}

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => NotifyingSessionRepository(
    DriftSessionRepository(ref.watch(appDatabaseProvider)),
    () => ref.read(dataVersionProvider.notifier).bump(),
  ),
);

final audioInputProvider = Provider<AudioInput>((ref) {
  final input = RecordAudioInput();
  ref.onDispose(input.dispose);
  return input;
});

final audioOutputProvider = Provider<AudioOutput>((ref) {
  final output = TempFileAudioOutput();
  ref.onDispose(output.dispose);
  return output;
});

// On-device voice (ADR-011): free STT/TTS for the ChatGPT plan path.

/// Device recognizer, or the recording sent to Gemini when the learner
/// picked it in settings and a Gemini key is stored.
final speechInputProvider = Provider<SpeechInput>((ref) {
  final settings = ref.watch(settingsStoreProvider);
  final gemini = ref.watch(_geminiClientProvider);
  final account = ref.watch(geminiAccountProvider);
  final selectModel = ref.watch(geminiModelSelectorProvider);
  String? model;
  Future<Duration> endSilence() async =>
      EndWait.parse(await settings.read(SettingKeys.endWait)).silence;
  return SwitchingSpeechInput(
    device: OsSpeechInput(endSilence: endSilence),
    recorded: RecordedSpeechInput(
      endSilence: endSilence,
      audio: ref.watch(audioInputProvider),
      transcribe: (wav, {context = const []}) async => gemini.transcribe(
        model: model ??= await selectModel(),
        wav: wav,
        context: context,
      ),
    ),
    useRecorded: () async =>
        await settings.read(SettingKeys.speechEngine) == 'gemini' &&
        await account.isSignedIn(),
  );
});

final speechOutputProvider = Provider<SpeechOutput>((ref) {
  final settings = ref.watch(settingsStoreProvider);
  final output = OsSpeechOutput(
    rate: () async =>
        parseSpeechRate(await settings.read(SettingKeys.speechRate)),
  );
  ref.onDispose(output.stop);
  return output;
});

/// Vault entry holding the user's OpenAI key (stored in DB as vault_key_ref).
const openAiKeyRef = 'provider.openai';

final openAiClientProvider = Provider<OpenAiClient>((ref) {
  final client = OpenAiClient(
    vault: ref.watch(credentialVaultProvider),
    keyRef: openAiKeyRef,
  );
  ref.onDispose(client.close);
  return client;
});

final llmProviderProvider = Provider<LlmProvider>(
  (ref) => ref.watch(openAiClientProvider),
);

final voiceProviderProvider = Provider<VoiceProvider>(
  (ref) => ref.watch(openAiClientProvider),
);

/// Lists the account's models and picks one per capability.
final modelSelectorProvider = Provider<Future<ModelSelection> Function()>((
  ref,
) {
  final llm = ref.watch(llmProviderProvider);
  return () async => selectOpenAiModels(await llm.listModels());
});

// ChatGPT plan usage (ADR-011): GPT billed to the user's ChatGPT plan.

final _chatGptAuthProvider = Provider<ChatGptAuth>(
  (ref) => ChatGptAuth(
    vault: ref.watch(credentialVaultProvider),
    openBrowser: (url) async {
      if (!await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      )) {
        throw const ProviderException(ProviderFailure.signInRequired);
      }
    },
    whenForeground: PlatformInfo.isMobileApp ? _untilResumed : null,
    // Matches the Android intent filter and the iOS URL scheme.
    returnLink: PlatformInfo.isMobileApp ? 'speakingcoach://signed-in' : null,
    // No loopback server in a browser: the learner pastes the address.
    pastedCallback: PlatformInfo.isWeb
        ? ref.watch(pastedCallbackProvider).request
        : null,
  ),
);

Future<void> _untilResumed() {
  if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
    return Future.value();
  }
  final resumed = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(
    onResume: () {
      listener.dispose();
      resumed.complete();
    },
  );
  return resumed.future;
}

final chatGptAccountProvider = Provider<ProviderAccount>(
  (ref) => ref.watch(_chatGptAuthProvider),
);

final _chatGptPlanClientProvider = Provider<ChatGptPlanClient>((ref) {
  final auth = ref.watch(_chatGptAuthProvider);
  final client = ChatGptPlanClient(accessToken: auth.accessToken);
  ref.onDispose(client.close);
  return client;
});

final chatGptLlmProvider = Provider<LlmProvider>(
  (ref) => ref.watch(_chatGptPlanClientProvider),
);

/// Picks the chat model offered to the signed-in ChatGPT account.
final chatGptModelSelectorProvider = Provider<Future<String> Function()>((ref) {
  final client = ref.watch(_chatGptPlanClientProvider);
  return () async => chatgpt.selectChatGptPlanModel(await client.planModels());
});

// Gemini with the user's free-tier key (ADR-015).

const geminiKeyRef = 'provider.gemini';

final _geminiClientProvider = Provider<GeminiClient>((ref) {
  final client = GeminiClient(
    vault: ref.watch(credentialVaultProvider),
    keyRef: geminiKeyRef,
  );
  ref.onDispose(client.close);
  return client;
});

final geminiAccountProvider = Provider<ProviderAccount>(
  (ref) => ApiKeyAccount(ref.watch(credentialVaultProvider), geminiKeyRef),
);

final geminiLlmProvider = Provider<LlmProvider>(
  (ref) => ref.watch(_geminiClientProvider),
);

final geminiModelSelectorProvider = Provider<Future<String> Function()>((ref) {
  final llm = ref.watch(geminiLlmProvider);
  return () async => gemini.selectGeminiModel(await llm.listModels());
});

// The AI the learner picked in settings; coaching goes through these.

final _activeAiProvider = Provider<ActiveAi>((ref) {
  final settings = ref.watch(settingsStoreProvider);
  return ActiveAi(
    choice: () async =>
        AiChoice.values.asNameMap()[await settings.read(
          SettingKeys.aiProvider,
        )] ??
        AiChoice.chatGpt,
    chatGpt: AiBackend(
      account: ref.watch(chatGptAccountProvider),
      llm: ref.watch(chatGptLlmProvider),
      selectModel: ref.watch(chatGptModelSelectorProvider),
    ),
    gemini: AiBackend(
      account: ref.watch(geminiAccountProvider),
      llm: ref.watch(geminiLlmProvider),
      selectModel: ref.watch(geminiModelSelectorProvider),
    ),
  );
});

final aiAccountProvider = Provider<ProviderAccount>(
  (ref) => ref.watch(_activeAiProvider).account,
);

final aiLlmProvider = Provider<LlmProvider>(
  (ref) => ref.watch(_activeAiProvider).llm,
);

final aiModelSelectorProvider = Provider<Future<String> Function()>(
  (ref) => ref.watch(_activeAiProvider).selectModel,
);

/// This build's release version, set by the release builds
/// (`--dart-define=APP_VERSION`); null for local builds, which then never
/// look for updates (ADR-018).
final currentVersionProvider = Provider<AppVersion?>(
  (ref) => AppVersion.tryParse(const String.fromEnvironment('APP_VERSION')),
);

final releaseFeedProvider = Provider<ReleaseFeed>((ref) {
  final client = newHttpClient();
  ref.onDispose(client.close);
  return PlatformInfo.isWeb
      ? DeployedWebFeed(client: client)
      : GithubReleaseFeed(client: client);
});

final appUpdaterProvider = Provider<AppUpdater>((ref) {
  if (PlatformInfo.isWeb) return ReloadUpdater();
  if (!PlatformInfo.isAndroid) return PageUpdater();
  final client = newHttpClient();
  ref.onDispose(client.close);
  return ApkUpdater(client: client, cacheDir: getTemporaryDirectory);
});

/// Opens the release page; the way out when [appUpdaterProvider] fails.
final releasePageOpenerProvider = Provider<AppUpdater>(
  (ref) => PlatformInfo.isWeb ? ReloadUpdater() : PageUpdater(),
);

/// Daily study reminders (local notifications; none on the web).
final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => PlatformInfo.isWeb
      ? UnsupportedReminderScheduler()
      : LocalReminderScheduler(),
);
