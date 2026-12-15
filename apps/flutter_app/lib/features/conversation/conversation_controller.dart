import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/audio/recognition_hints.dart';
import '../../domain/audio/speech_io.dart';
import '../../domain/audio/voiced_time.dart';
import '../../domain/conversation/conversation_policy.dart';
import '../../domain/conversation/conversation_session_controller.dart';
import '../../domain/conversation/prompt_composer.dart';
import '../../domain/conversation/reply_speech.dart';
import '../../domain/conversation/session_enums.dart';
import '../../domain/conversation/session_types.dart';
import '../../domain/credentials/provider_account.dart';
import '../../domain/feedback/feedback.dart';
import '../../domain/learning/focus.dart';
import '../../domain/learning/phrase_coach.dart';
import '../../domain/providers/ai_provider.dart';
import '../../domain/providers/provider_failure.dart';
import '../../domain/sessions/session_records.dart';
import '../../domain/sessions/session_repository.dart';
import '../../domain/settings/settings_store.dart';
import 'conversation_request.dart';

/// One line of the transcript. [isRequest] marks quick-action lines
/// ("Could you give me a hint?"), which aren't the learner's own answers.
final class ConversationTurn {
  const ConversationTurn(
    this.speaker,
    this.text, {
    this.isRequest = false,
    this.id,
  });

  final Speaker speaker;
  final String text;
  final bool isRequest;

  /// Stored turn id, once saved.
  final int? id;
}

final class ConversationState {
  const ConversationState({
    this.signedIn,
    this.setup = const SessionSetup(),
    this.sessionId,
    this.phase = SessionPhase.idle,
    this.pauseReason,
    this.elapsed = Duration.zero,
    this.turns = const [],
    this.partial = '',
    this.speechUnavailable = false,
    this.speechIssue,
    this.hintSuggested = false,
    this.subtitles = true,
    this.handsFree = false,
    this.draft,
    this.failure,
    this.upgrades = const {},
  });

  /// Null until the account has been checked.
  final bool? signedIn;
  final SessionSetup setup;
  final int? sessionId;

  /// Turn-taking state from [ConversationSessionController] (spec §7.3).
  final SessionPhase phase;
  final PauseReason? pauseReason;

  /// Active (unpaused) time.
  final Duration elapsed;
  final List<ConversationTurn> turns;
  final String partial;
  final bool speechUnavailable;

  /// Why the last listen failed (network, mic, busy…); null when fine.
  final SpeechIssue? speechIssue;
  final bool hintSuggested;
  final bool subtitles;

  /// Listen again on its own once the AI has finished speaking (P2-1).
  final bool handsFree;

  /// Recognized speech waiting in the input box to be checked (P2-2).
  final String? draft;
  final ProviderFailure? failure;

  bool get active => switch (phase) {
    SessionPhase.listening ||
    SessionPhase.userSpeaking ||
    SessionPhase.processing ||
    SessionPhase.aiSpeaking => true,
    _ => false,
  };
  bool get ended => phase == SessionPhase.ended;
  bool get paused => phase == SessionPhase.paused;
  bool get connectionLost =>
      paused && pauseReason == PauseReason.connectionLost;

  /// Learner can type, act or start talking.
  /// Typing or a quick action is possible; while listening it ends the
  /// listening first.
  bool get learnerCanAct =>
      phase == SessionPhase.listening ||
      phase == SessionPhase.aiSpeaking ||
      phase == SessionPhase.userSpeaking;

  /// More natural versions of the learner's lines, by turn id (shown under
  /// them when the setting is on).
  final Map<int, PhraseUpgrade> upgrades;

  int get learnerAnswers =>
      turns.where((t) => t.speaker == Speaker.user && !t.isRequest).length;

  static const _unset = Object();

  ConversationState copyWith({
    bool? signedIn,
    SessionSetup? setup,
    int? sessionId,
    SessionPhase? phase,
    Object? pauseReason = _unset,
    Duration? elapsed,
    List<ConversationTurn>? turns,
    String? partial,
    bool? speechUnavailable,
    Object? speechIssue = _unset,
    bool? hintSuggested,
    bool? subtitles,
    Map<int, PhraseUpgrade>? upgrades,
    bool? handsFree,
    Object? draft = _unset,
    Object? failure = _unset,
  }) => ConversationState(
    signedIn: signedIn ?? this.signedIn,
    setup: setup ?? this.setup,
    sessionId: sessionId ?? this.sessionId,
    phase: phase ?? this.phase,
    pauseReason: identical(pauseReason, _unset)
        ? this.pauseReason
        : pauseReason as PauseReason?,
    elapsed: elapsed ?? this.elapsed,
    turns: turns ?? this.turns,
    partial: partial ?? this.partial,
    speechUnavailable: speechUnavailable ?? this.speechUnavailable,
    speechIssue: identical(speechIssue, _unset)
        ? this.speechIssue
        : speechIssue as SpeechIssue?,
    hintSuggested: hintSuggested ?? this.hintSuggested,
    subtitles: subtitles ?? this.subtitles,
    upgrades: upgrades ?? this.upgrades,
    handsFree: handsFree ?? this.handsFree,
    draft: identical(draft, _unset) ? this.draft : draft as String?,
    failure: identical(failure, _unset)
        ? this.failure
        : failure as ProviderFailure?,
  );
}

final conversationProvider =
    NotifierProvider.autoDispose<ConversationController, ConversationState>(
      ConversationController.new,
    );

/// S06 live conversation: turn-taking through the session state machine,
/// prompts from PromptComposer + ConversationPolicy, on-device voice, and
/// every turn saved as it happens so a closed app can be resumed.
class ConversationController extends Notifier<ConversationState> {
  static const _log = AppLogger('conversation');
  static const _composer = PromptComposer();

  /// Stand in for a learner message so the AI can take the first turn;
  /// never shown or stored.
  static const _kickoff = '[The learner has joined the session.]';
  static const _back = '[The learner is back.]';
  static const _openingNote =
      'The session is starting: greet the learner in a few words and ask '
      'your first question.';
  static const _resumeNote =
      'The learner is back after a break: in one short sentence, pick up '
      'where you left off with a question.';

  late ProviderAccount _account;
  late LlmProvider _llm;
  late Future<String> Function() _selectModel;
  late SpeechInput _mic;
  late SpeechOutput _voice;
  late SettingsStore _settings;
  late SessionRepository _sessions;
  late DateTime Function() _now;

  final _machine = ConversationSessionController();
  late ConversationPolicy _policy;
  String? _model;
  bool _speakReplies = true;

  DateTime? _sessionStartedAt;
  Duration _activeBefore = Duration.zero;
  DateTime? _activeSince;
  DateTime? _listeningSince;
  Timer? _ticker;
  Future<void>? _replying;
  List<String> _retryNotes = const [];

  /// Notes of the reply being streamed, and of one cut off by a pause
  /// (asked again on resume so the learner's turn still gets an answer).
  List<String>? _streamingNotes;
  List<String>? _pendingNotes;

  /// Hands-free: empty results in a row (stops after [_maxMisses]), a stop
  /// by the learner (no retry until the next AI turn), and a listen being
  /// cut short so the learner can type or act instead.
  static const _maxMisses = 2;
  int _misses = 0;
  bool _holdAuto = false;
  bool _discardSpeech = false;
  Future<void>? _listening;

  /// Check recognized speech before sending; its estimated speaking time
  /// goes with the text once sent.
  bool _confirmSpeech = false;
  int? _draftSpeechMs;

  /// Listen during the AI's speech and take the floor on the first words
  /// (earphones only). [_cancelWatch] ends a watch that hasn't started.
  bool _autoBargeIn = false;
  bool _cancelWatch = false;

  /// Show a more natural version under each learner line (settings).
  bool _inlineUpgrade = false;

  /// Bumped when the learner takes the floor: the reply being read stops
  /// there, even while more of it streams in.
  int _hush = 0;

  /// From earlier sessions (P2-4): expressions to reuse and a mistake that
  /// keeps coming back.
  List<String> _reviewExpressions = const [];
  ErrorCategory? _focus;

  /// "Random" topic: a per-session seed and recent topics to avoid.
  final int _topicSeed = Random().nextInt(100000);
  List<String> _recentTopics = const [];

  @override
  ConversationState build() {
    _account = ref.watch(aiAccountProvider);
    _llm = ref.watch(aiLlmProvider);
    _selectModel = ref.watch(aiModelSelectorProvider);
    _mic = ref.watch(speechInputProvider);
    _voice = ref.watch(speechOutputProvider);
    _settings = ref.watch(settingsStoreProvider);
    _sessions = ref.watch(sessionRepositoryProvider);
    _now = ref.watch(clockProvider);
    ref.onDispose(() {
      _ticker?.cancel();
      unawaited(_mic.stop());
      unawaited(_voice.stop());
    });
    final request = ref.read(conversationRequestProvider);
    final setup = switch (request) {
      NewSession(:final setup) => setup,
      ResumeSession() => const SessionSetup(),
    };
    _policy = ConversationPolicy(length: setup.length);
    unawaited(_open(request));
    return ConversationState(setup: setup);
  }

  Future<void> _open(ConversationRequest request) async {
    final signedIn = await _account.isSignedIn();
    _speakReplies = await _settings.read(SettingKeys.speakReplies) != 'false';
    final handsFree = await _settings.read(SettingKeys.handsFree) != 'false';
    _confirmSpeech = await _settings.read(SettingKeys.confirmSpeech) == 'true';
    _autoBargeIn = await _settings.read(SettingKeys.autoBargeIn) == 'true';
    _inlineUpgrade = await _settings.read(SettingKeys.inlineUpgrade) == 'true';
    if (!ref.mounted) return;
    state = state.copyWith(signedIn: signedIn, handsFree: handsFree);
    if (!signedIn) return;

    _dispatch(const StartRequested());
    try {
      _model = await _selectModel();
    } on ProviderException catch (e) {
      _onFailure(e, notes: const []);
      return;
    }
    if (!ref.mounted) return;
    final now = _now();
    _reviewExpressions = [
      for (final e in await _sessions.recentExpressions(limit: 5)) e.phrase,
    ];
    _focus = focusArea(
      await _sessions.correctionStats(since: now.subtract(focusWindow)),
      now,
    );
    if (state.setup.aiTopic) {
      _recentTopics = {
        for (final s in (await _sessions.list()).take(10)) ...[
          ?s.setup.topic,
          ?s.nextTopic,
        ],
      }.toList();
    }
    if (!ref.mounted) return;

    final String note;
    switch (request) {
      case NewSession(:final setup):
        _sessionStartedAt = _now();
        final id = await _sessions.start(setup, _sessionStartedAt!);
        if (!ref.mounted) return;
        state = state.copyWith(sessionId: id);
        note = _openingNote;
      case ResumeSession(:final sessionId):
        final detail = await _sessions.load(sessionId);
        if (!ref.mounted) return;
        if (detail == null) {
          _dispatch(const EndRequested());
          return;
        }
        final last = detail.turns.isEmpty
            ? detail.summary.startedAt
            : detail.turns.last.startedAt;
        _sessionStartedAt = detail.summary.startedAt;
        _activeBefore = last.difference(detail.summary.startedAt);
        _policy = ConversationPolicy(length: detail.summary.setup.length);
        state = state.copyWith(
          sessionId: sessionId,
          setup: detail.summary.setup,
          elapsed: _activeBefore,
          turns: [
            for (final t in detail.turns)
              ConversationTurn(
                t.speaker,
                t.text,
                isRequest: t.isRequest,
                id: t.id,
              ),
          ],
        );
        note = _resumeNote;
    }

    _dispatch(const Connected());
    _activeSince = _now();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    _dispatch(const AssistantTurnRequested());
    await _startReply(notes: [note]);
  }

  /// Learner's own answer, typed.
  Future<void> send(String text) async {
    final message = text.trim();
    if (message.isEmpty || !state.learnerCanAct) return;
    final speechMs = state.draft == null ? null : _draftSpeechMs;
    state = state.copyWith(draft: null);
    _draftSpeechMs = null;
    await _takeFloor();
    if (!_dispatch(const TextSubmitted())) return;
    await _learnerTurn(message, speechMs: speechMs);
  }

  /// Puts [text] in the input box (e.g. from "In English?") to send or say.
  void useDraft(String text) {
    _draftSpeechMs = null;
    state = state.copyWith(draft: text);
  }

  /// Quick action (hint, repeat, slower, correct, change topic).
  Future<void> act(CoachAction action) async {
    if (!state.learnerCanAct) return;
    await _takeFloor();
    if (!_dispatch(const AssistantTurnRequested())) return;
    final request = _policy.act(action);
    await _saveTurn(
      ConversationTurn(Speaker.user, request.userText, isRequest: true),
    );
    await _startReply(notes: request.notes);
  }

  /// Listens for one utterance with the on-device recognizer and sends it.
  /// While the AI speaks this is barge-in: its voice stops at once.
  Future<void> talk() async {
    _misses = 0;
    await _listen();
  }

  /// One utterance; true when something was heard and sent. With [watch]
  /// it runs while the AI speaks and only takes the floor (barge-in) once
  /// words are recognized; silence leaves the AI speaking.
  Future<bool> _listen({bool watch = false}) async {
    if (!state.learnerCanAct || state.phase == SessionPhase.userSpeaking) {
      return false;
    }
    if (!await _mic.ensureAvailable()) {
      if (ref.mounted && !watch) {
        state = state.copyWith(speechUnavailable: true);
      }
      return false;
    }
    if (!ref.mounted) return false;
    if (watch) {
      if (_cancelWatch) return false;
    } else if (!_dispatch(const SpeechStarted())) {
      return false;
    }
    var bargedIn = false;
    state = state.copyWith(
      partial: '',
      speechUnavailable: false,
      speechIssue: null,
      hintSuggested: false,
      failure: null,
    );
    DateTime? first;
    DateTime? last;
    final meter = VoicedTimeMeter();
    final listened = Completer<void>();
    _listening = listened.future;
    final String heard;
    try {
      heard = await _mic.listenOnce(
        hints: _hints(),
        onPartial: (p) {
          if (watch && !bargedIn) {
            if (p.trim().isEmpty || state.phase != SessionPhase.aiSpeaking) {
              return;
            }
            // The learner talks over the AI: its voice stops now.
            bargedIn = _dispatch(const SpeechStarted());
            if (!bargedIn) return;
          }
          first ??= _now();
          last = _now();
          if (ref.mounted) state = state.copyWith(partial: p);
        },
        onLevel: (level) => meter.add(_now(), level),
      );
    } finally {
      listened.complete();
      _listening = null;
    }
    if (!ref.mounted || (watch && !bargedIn)) return false;
    state = state.copyWith(partial: '');
    final text = heard.trim();
    final discard = _discardSpeech;
    _discardSpeech = false;
    if (text.isEmpty || discard || state.phase != SessionPhase.userSpeaking) {
      _dispatch(const SpeechDiscarded());
      if (text.isEmpty && !discard) _onSpeechIssue(_mic.lastIssue);
      return false;
    }
    _misses = 0;
    // Input level above the noise floor (P2-3) when the levels allow it;
    // otherwise recognizer timing (an estimate, B2).
    final voiced = meter.voiced;
    final speechMs = voiced != null
        ? voiced.inMilliseconds
        : first != null && last != null && last!.isAfter(first!)
        ? last!.difference(first!).inMilliseconds
        : null;
    _levelMeasured = voiced != null;
    if (_confirmSpeech) {
      // To the input box; sent when the learner taps send.
      _dispatch(const SpeechDiscarded());
      _draftSpeechMs = speechMs;
      state = state.copyWith(draft: text);
      return true;
    }
    _dispatch(const SpeechEnded());
    await _learnerTurn(text, speechMs: speechMs);
    return true;
  }

  /// Permission problems switch the session to typing; device and network
  /// problems are shown and stop hands-free from retrying into them.
  void _onSpeechIssue(SpeechIssue? issue) {
    switch (issue) {
      case null || SpeechIssue.noSpeech:
        return;
      case SpeechIssue.permission:
        state = state.copyWith(speechUnavailable: true);
      default:
        state = state.copyWith(speechIssue: issue);
    }
    _holdAuto = true;
  }

  /// The AI has finished its turn: hands-free listens again.
  void _afterAssistantTurn() {
    _misses = 0;
    _holdAuto = false;
    _autoListen();
  }

  void _autoListen() {
    if (!ref.mounted ||
        !state.handsFree ||
        !_speakReplies ||
        state.speechUnavailable ||
        state.phase != SessionPhase.listening) {
      return;
    }
    unawaited(() async {
      if (await _listen() || _holdAuto) return;
      // Nothing heard: try again, then leave the mic to the learner.
      if (++_misses < _maxMisses) _autoListen();
    }());
  }

  Future<void> setHandsFree(bool on) async {
    state = state.copyWith(handsFree: on);
    await _settings.write(SettingKeys.handsFree, '$on');
    if (on) {
      _misses = 0;
      _holdAuto = false;
      _autoListen();
    }
  }

  /// Ends listening; what was heard is still sent. Hands-free waits for
  /// the next AI turn instead of listening again.
  Future<void> stopListening() {
    _holdAuto = true;
    return _mic.stop();
  }

  /// The setup and the coach's latest lines, which answers tend to echo.
  List<String> _hints() {
    final setup = state.setup;
    final coach = [
      for (final t in state.turns.reversed)
        if (t.speaker == Speaker.assistant) t.text,
    ];
    return recognitionHints(
      phrases: [?setup.topic, ?setup.role, ?setup.goal],
      texts: coach.take(3),
    );
  }

  void toggleSubtitles() => state = state.copyWith(subtitles: !state.subtitles);

  Future<void> pause() => _pause(const PauseRequested());

  /// The app went to the background or the screen locked: stop listening
  /// and speaking (spec §3.3). The learner resumes when back.
  Future<void> appHidden() => _pause(const PauseRequested(inBackground: true));

  Future<void> _pause(PauseRequested event) async {
    if (!state.active) return;
    _pendingNotes = _streamingNotes;
    _dispatch(event);
    await _mic.stop();
    await _voice.stop();
  }

  /// Resume after a user pause, or reconnect after a lost connection and
  /// retry the request that failed.
  Future<void> resume() async {
    if (!state.paused) return;
    final reconnecting = state.connectionLost;
    if (!_dispatch(const ResumeRequested())) return;
    if (!reconnecting) {
      final pending = _pendingNotes;
      _pendingNotes = null;
      if (pending != null && _dispatch(const AssistantTurnRequested())) {
        await _startReply(notes: pending);
      } else {
        _afterAssistantTurn();
      }
      return;
    }
    _dispatch(const Connected());
    if (_dispatch(const AssistantTurnRequested())) {
      await _startReply(notes: _retryNotes);
    }
  }

  /// "Continue with text": replies stop being read aloud, then reconnect.
  Future<void> continueAsText() async {
    _speakReplies = false;
    await resume();
  }

  /// Updates the timer and the silence-based hint suggestion.
  void tick() {
    if (!ref.mounted || _sessionStartedAt == null) return;
    final now = _now();
    final since = _listeningSince;
    state = state.copyWith(
      elapsed: _activeElapsed(now),
      hintSuggested:
          state.phase == SessionPhase.listening &&
          since != null &&
          _policy.suggestHint(now.difference(since)),
    );
  }

  /// Ends and saves the session. The screen then opens the result (A7).
  Future<void> end() async {
    if (state.ended) return;
    final elapsed = _activeElapsed(_now());
    _ticker?.cancel();
    _dispatch(const EndRequested());
    await _mic.stop();
    await _voice.stop();
    await _replying;
    final id = state.sessionId;
    if (id != null) {
      await _sessions.finish(
        id,
        status: state.learnerAnswers > 0
            ? SessionStatus.completed
            : SessionStatus.abandoned,
        // Active time, so a resumed session doesn't count the break.
        endedAt: (_sessionStartedAt ?? _now()).add(elapsed),
        stats: _stats(),
      );
    }
    if (ref.mounted) {
      state = state.copyWith(elapsed: elapsed, hintSuggested: false);
    }
  }

  /// Every timed learner turn was measured from input levels.
  bool _userFromLevels() => [
    for (final e in _speechMs.entries)
      if (state.turns.any((t) => t.id == e.key && t.speaker == Speaker.user))
        e.key,
  ].every(_fromLevels.contains);

  SpeechStats _stats() {
    var userMs = 0;
    var assistantMs = 0;
    var userMeasured = false;
    var assistantMeasured = false;
    for (final ms in _speechMs.entries) {
      final turn = state.turns.where((t) => t.id == ms.key).firstOrNull;
      if (turn == null) continue;
      if (turn.speaker == Speaker.user) {
        userMs += ms.value;
        userMeasured = true;
      } else {
        assistantMs += ms.value;
        assistantMeasured = true;
      }
    }
    return SpeechStats(
      userMs: userMs,
      assistantMs: assistantMs,
      turnCount: state.learnerAnswers,
      // The ratio needs both sides. Input levels measure speech more
      // directly than recognizer timing (P2-3), so they rate higher.
      confidence: !userMeasured || !assistantMeasured
          ? null
          : _userFromLevels()
          ? 0.7
          : 0.5,
    );
  }

  final _speechMs = <int, int>{};

  /// Learner turns whose time came from input levels rather than
  /// recognizer timing.
  final _fromLevels = <int>{};
  bool _levelMeasured = false;

  Duration _activeElapsed(DateTime now) {
    final since = _activeSince;
    return since == null || !state.active
        ? _activeBefore
        : _activeBefore + now.difference(since);
  }

  /// Lets the learner take the turn while the AI is speaking.
  Future<void> _takeFloor() async {
    if (state.phase == SessionPhase.userSpeaking) {
      // Typing or a quick action while listening: drop the listen.
      _discardSpeech = true;
      _holdAuto = true;
      await _mic.stop();
      await _listening;
      return;
    }
    if (state.phase != SessionPhase.aiSpeaking) return;
    _hush++;
    await _voice.stop();
    await _replying;
  }

  Future<void> _learnerTurn(String text, {int? speechMs}) async {
    _policy.learnerSpoke();
    final question = state.turns
        .where((t) => t.speaker == Speaker.assistant)
        .lastOrNull
        ?.text;
    final id = await _saveTurn(
      ConversationTurn(Speaker.user, text),
      speechMs: speechMs,
    );
    if (_inlineUpgrade && id != null) {
      unawaited(_upgrade(id, text, question));
    }
    await _startReply();
  }

  /// Asks, beside the reply, for a more natural version of [text]. Failures
  /// only mean nothing is shown.
  Future<void> _upgrade(int id, String text, String? question) async {
    final model = _model;
    if (model == null || text.split(RegExp(r'\s+')).length < 3) return;
    try {
      final up = await PhraseCoach(_llm)
          .upgrade(model: model, sentence: text, context: question);
      if (up == null || !ref.mounted) return;
      state = state.copyWith(upgrades: {...state.upgrades, id: up});
    } on ProviderException catch (e) {
      _log.info('upgrade skipped: ${e.failure.name}');
    }
  }

  /// Shows the turn (in place of [replacing], if given), stores it and
  /// returns its id.
  Future<int?> _saveTurn(
    ConversationTurn turn, {
    int? speechMs,
    ConversationTurn? replacing,
  }) async {
    final at = _now();
    final shown = replacing != null && state.turns.contains(replacing);
    state = state.copyWith(
      turns: shown
          ? [for (final t in state.turns) identical(t, replacing) ? turn : t]
          : [...state.turns, turn],
      hintSuggested: false,
      failure: null,
    );
    final id = state.sessionId;
    if (id == null) return null;
    final saved = await _sessions.addTurn(
      id,
      TurnRecord(
        speaker: turn.speaker,
        text: turn.text,
        startedAt: at,
        isRequest: turn.isRequest,
        speechMs: speechMs,
      ),
    );
    if (speechMs != null) _speechMs[saved] = speechMs;
    if (speechMs != null && turn.speaker == Speaker.user && _levelMeasured) {
      _fromLevels.add(saved);
    }
    _levelMeasured = false;
    if (!ref.mounted) return saved;
    state = state.copyWith(
      turns: [
        for (final t in state.turns)
          identical(t, turn)
              ? ConversationTurn(
                  t.speaker,
                  t.text,
                  isRequest: t.isRequest,
                  id: saved,
                )
              : t,
      ],
    );
    return saved;
  }

  Future<void> _startReply({List<String> notes = const []}) {
    final reply = _reply(notes: notes);
    _replying = reply;
    return reply;
  }

  Future<void> _reply({required List<String> notes}) async {
    final model = _model;
    final turn = _machine.state.turn;
    if (model == null) return;
    final history = [
      for (final t in state.turns)
        ChatMessage(
          t.speaker == Speaker.user ? ChatRole.user : ChatRole.assistant,
          t.text,
        ),
    ];
    final elapsed = _activeElapsed(_now());
    final setup = state.setup;
    final messages = _composer.compose(
      PromptContext(
        mode: setup.mode,
        level: setup.level,
        topic: setup.topic,
        goal: setup.goal,
        role: setup.role,
        reviewExpressions: _reviewExpressions,
        focusArea: _focus,
        aiTopic: setup.aiTopic,
        topicSeed: _topicSeed,
        avoidTopics: _recentTopics,
      ),
      [
        ...history,
        if (history.isEmpty)
          const ChatMessage(ChatRole.user, _kickoff)
        else if (history.last.role == ChatRole.assistant)
          const ChatMessage(ChatRole.user, _back),
      ],
      policyNotes: [..._policy.standingNotes(elapsed), ...notes],
    );

    final text = StringBuffer();
    ConversationTurn? streaming;
    var started = false;
    var cut = false;
    bool current() =>
        ref.mounted &&
        _machine.state.turn == turn &&
        (state.phase == SessionPhase.processing ||
            state.phase == SessionPhase.aiSpeaking);

    // Read aloud sentence by sentence while the rest streams in, so the
    // learner hears the start of the reply without waiting for all of it.
    final speech = ReplySpeechBuffer();
    final hush = _hush;
    final spoken = Completer<void>();
    var speaking = false;
    var replyDone = false;
    DateTime? spokenAt;
    void speakNext() {
      if (speaking || spoken.isCompleted) return;
      final silenced = !_speakReplies || !current() || _hush != hush;
      final part = silenced ? null : speech.take(end: replyDone);
      if (part == null) {
        if (replyDone || silenced) spoken.complete();
        return;
      }
      speaking = true;
      spokenAt ??= _now();
      unawaited(() async {
        try {
          await _voice.speak(part, slow: _policy.slower);
        } on Object catch (e) {
          _log.warning('speak failed: ${e.runtimeType}');
        } finally {
          speaking = false;
          speakNext();
        }
      }());
    }

    _streamingNotes = notes;
    try {
      await for (final chunk in _llm.streamChat(
        model: model,
        messages: messages,
      )) {
        if (!current()) {
          cut = true;
          break;
        }
        if (chunk case TextDelta(text: final delta)) {
          if (!started) {
            started = true;
            _dispatch(ResponseStarted(turn: turn));
          }
          text.write(delta);
          speech.add(delta);
          speakNext();
          final line = ConversationTurn(Speaker.assistant, text.toString());
          state = state.copyWith(
            turns: [
              for (final t in state.turns)
                if (!identical(t, streaming)) t,
              line,
            ],
          );
          streaming = line;
        }
      }
      _streamingNotes = null;
      if (!ref.mounted) return;
      if (cut) {
        // Paused or talked over before the reply was complete: drop the
        // fragment (a pause asks again on resume).
        state = state.copyWith(
          turns: [
            for (final t in state.turns)
              if (!identical(t, streaming)) t,
          ],
        );
        return;
      }
      _pendingNotes = null;
      final reply = text.toString().trim();
      if (!started) _dispatch(ResponseStarted(turn: turn));
      replyDone = true;
      speakNext();
      if (reply.isNotEmpty) {
        int? spokenMs;
        if (_speakReplies && current()) {
          _cancelWatch = false;
          final watching = _autoBargeIn && state.handsFree && !_confirmSpeech
              ? _listen(watch: true)
              : null;
          await spoken.future;
          if (spokenAt case final at?) {
            spokenMs = _now().difference(at).inMilliseconds;
          }
          if (watching != null && state.phase == SessionPhase.aiSpeaking) {
            // Nobody spoke over it: end the watch before listening again.
            _cancelWatch = true;
            await _mic.stop();
            await watching;
          }
        }
        // Saved after speaking so the measured time goes with it.
        await _saveTurn(
          ConversationTurn(Speaker.assistant, reply),
          speechMs: spokenMs,
          replacing: streaming,
        );
      }
      if (_policy.correctionDue(elapsed)) _policy.correctionGiven(elapsed);
      if (_dispatch(ResponseEnded(turn: turn))) _afterAssistantTurn();
    } on ProviderException catch (e) {
      _streamingNotes = null;
      // Don't keep reading a reply that failed half way.
      if (spokenAt != null) await _voice.stop();
      if (ref.mounted) {
        state = state.copyWith(
          turns: [
            for (final t in state.turns)
              if (!identical(t, streaming)) t,
          ],
        );
      }
      _onFailure(e, notes: notes, turn: turn);
    }
  }

  void _onFailure(
    ProviderException e, {
    required List<String> notes,
    int? turn,
  }) {
    _log.warning('request failed: $e');
    if (!ref.mounted) return;
    switch (e.failure) {
      case ProviderFailure.network:
        _retryNotes = notes;
        _dispatch(const ConnectionLost());
        state = state.copyWith(failure: e.failure);
      case ProviderFailure.signInRequired:
        _dispatch(const EndRequested());
        state = state.copyWith(signedIn: false, failure: e.failure);
      default:
        if (turn != null) _dispatch(ResponseFailed(turn: turn));
        state = state.copyWith(failure: e.failure);
    }
  }

  /// Feeds the state machine and mirrors its phase. Returns false when the
  /// event was rejected (stale or not valid now).
  bool _dispatch(SessionEvent event) {
    final result = _machine.dispatch(event);
    switch (result) {
      case Rejected():
        _log.info('ignored: $result');
        return false;
      case Accepted(:final to, :final interruptsAssistant):
        if (interruptsAssistant) unawaited(_voice.stop());
        if (to.phase == SessionPhase.listening) _listeningSince = _now();
        if (state.active && to.phase == SessionPhase.paused) {
          _activeBefore = _activeElapsed(_now());
          _activeSince = null;
        }
        if (to.phase != SessionPhase.paused &&
            _activeSince == null &&
            state.paused) {
          _activeSince = _now();
        }
        if (ref.mounted) {
          state = state.copyWith(
            phase: to.phase,
            pauseReason: to.pauseReason,
            hintSuggested: false,
          );
        }
        return true;
    }
  }
}
