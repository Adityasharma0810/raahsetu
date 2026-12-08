import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/api/api_exception.dart';
import '../../providers/auth_provider.dart';
import 'assistant_models.dart';
import 'assistant_repository.dart';
import 'form_patch.dart';

class AssistantState {
  const AssistantState({
    this.messages = const <ChatMessage>[],
    this.busy = false,
    this.sessionId,
    this.suggestions = const <String>[],
    this.writesEnabled = true,
    this.language = 'hi-IN',
    this.speakReplies = false,
  });

  final List<ChatMessage> messages;
  final bool busy;
  final String? sessionId;
  final List<String> suggestions;
  final bool writesEnabled;
  final String language;
  final bool speakReplies;

  AssistantState copyWith({
    List<ChatMessage>? messages,
    bool? busy,
    String? sessionId,
    bool clearSession = false,
    List<String>? suggestions,
    bool? writesEnabled,
    String? language,
    bool? speakReplies,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      busy: busy ?? this.busy,
      sessionId: clearSession ? null : (sessionId ?? this.sessionId),
      suggestions: suggestions ?? this.suggestions,
      writesEnabled: writesEnabled ?? this.writesEnabled,
      language: language ?? this.language,
      speakReplies: speakReplies ?? this.speakReplies,
    );
  }
}

class AssistantController extends Notifier<AssistantState> {
  int _seq = 0;

  @override
  AssistantState build() {
    // A different signed-in user must never see the previous user's chat.
    ref.watch(authControllerProvider.select((AsyncValue<AppProfile?> v) => v.valueOrNull?.id));
    return const AssistantState();
  }

  AssistantRepository get _repo => ref.read(assistantRepositoryProvider);

  String _nextId() => 'm${_seq++}';

  void _add(ChatMessage message) {
    state = state.copyWith(messages: <ChatMessage>[...state.messages, message]);
  }

  void _addError(String text) {
    _add(ChatMessage(id: _nextId(), role: ChatRole.assistant, text: text, isError: true, isReply: true));
  }

  void setLanguage(String code) => state = state.copyWith(language: code);

  void setSpeakReplies(bool value) => state = state.copyWith(speakReplies: value);

  /// Adds an assistant-side note (used for `show_message` actions).
  void addNote(String text) =>
      _add(ChatMessage(id: _nextId(), role: ChatRole.assistant, text: text));

  /// Opens (or resumes) the backend session and shows the greeting once.
  Future<bool> start() async {
    if (state.sessionId != null) return true;
    try {
      final AssistantSessionInfo info = await _repo.createSession(state.language);
      final bool first = state.messages.isEmpty;
      state = state.copyWith(
        sessionId: info.sessionId,
        suggestions: info.suggestedPrompts,
        writesEnabled: info.writesEnabled,
        messages: first && info.greeting.isNotEmpty
            ? <ChatMessage>[
                ChatMessage(id: _nextId(), role: ChatRole.assistant, text: info.greeting),
              ]
            : state.messages,
      );
      return true;
    } on Object catch (error) {
      _addError(_friendly(error));
      return false;
    }
  }

  /// Sends one user message. Returns the reply so the UI can run its actions.
  Future<AssistantReply?> send(String text, {String? screen}) async {
    final String message = text.trim();
    if (message.isEmpty || state.busy) return null;
    _add(ChatMessage(id: _nextId(), role: ChatRole.user, text: message));
    state = state.copyWith(busy: true);
    try {
      if (!await start()) return null;
      final Map<String, dynamic>? form = AssistantFormRegistry.snapshot == null
          ? null
          : <String, dynamic>{
              'id': AssistantFormRegistry.formId,
              ...AssistantFormRegistry.snapshot!(),
            };
      final AssistantReply reply = await _repo.chat(
        sessionId: state.sessionId!,
        message: message,
        locale: state.language,
        screen: screen,
        form: form,
      );
      int filled = 0;
      for (final AssistantAction action in reply.actions) {
        if (action.type == 'form.patch') {
          final Object? fields = action.data['fields'];
          if (fields is Map<String, dynamic>) filled += fields.length;
        }
      }
      _add(ChatMessage(
        id: _nextId(),
        role: ChatRole.assistant,
        text: reply.reply,
        isReply: true,
        pending: reply.pending,
        formFilled: filled,
      ));
      return reply;
    } on ApiException catch (error) {
      if (error.statusCode == 404) {
        state = state.copyWith(clearSession: true); // stale session: next send starts a new one
      }
      _addError(_friendly(error));
      return null;
    } on Object catch (error) {
      _addError(_friendly(error));
      return null;
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  void _updateMessage(String id, ChatMessage Function(ChatMessage) change) {
    state = state.copyWith(
      messages: <ChatMessage>[
        for (final ChatMessage m in state.messages) m.id == id ? change(m) : m,
      ],
    );
  }

  /// Confirms the specific proposal selected by the user.
  Future<ConfirmResult?> confirm(String messageId) async {
    final ChatMessage? message = _find(messageId);
    final PendingAction? pending = message?.pending;
    if (pending == null || message!.pendingStatus == PendingStatus.working) return null;
    _updateMessage(messageId, (ChatMessage m) => m.copyWith(pendingStatus: PendingStatus.working));
    try {
      final ConfirmResult result = await _repo.confirm(pending.actionId);
      _updateMessage(
        messageId,
        (ChatMessage m) => m.copyWith(
          pendingStatus: result.ok ? PendingStatus.confirmed : PendingStatus.failed,
          pendingNote: result.ok ? 'Done.' : 'Could not complete (${result.status}).',
          openRoute: result.ok ? result.navigate : null,
        ),
      );
      return result;
    } on Object catch (error) {
      _updateMessage(
        messageId,
        (ChatMessage m) => m.copyWith(pendingStatus: PendingStatus.failed, pendingNote: _friendly(error)),
      );
      return null;
    }
  }

  Future<void> cancel(String messageId) async {
    final PendingAction? pending = _find(messageId)?.pending;
    if (pending == null) return;
    try {
      await _repo.cancel(pending.actionId);
      _updateMessage(
        messageId,
        (ChatMessage m) => m.copyWith(pendingStatus: PendingStatus.cancelled, pendingNote: 'Cancelled.'),
      );
    } on Object catch (error) {
      _updateMessage(messageId, (ChatMessage m) => m.copyWith(pendingNote: _friendly(error)));
    }
  }

  ChatMessage? _find(String id) {
    for (final ChatMessage m in state.messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  void clear() => state = AssistantState(language: state.language, speakReplies: state.speakReplies);

  static String _friendly(Object error) {
    if (error is ApiException) {
      switch (error.statusCode) {
        case 404:
          return 'The assistant session expired. Please send your message again.';
        case 401:
          return 'Please sign in again.';
        default:
          return error.detail;
      }
    }
    if (error is TimeoutException) {
      return 'The assistant is taking too long. Please try again, or use the form.';
    }
    if (error is http.ClientException || error.toString().contains('SocketException')) {
      return 'The assistant needs an internet connection. You can still use the form.';
    }
    return 'Something went wrong. Please try again, or use the form.';
  }
}

final NotifierProvider<AssistantController, AssistantState> assistantControllerProvider =
    NotifierProvider<AssistantController, AssistantState>(AssistantController.new);
