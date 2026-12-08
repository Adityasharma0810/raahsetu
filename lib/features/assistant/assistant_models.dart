/// Wire models for the RaahSetu assistant.
///
/// The backend validates everything the AI returns. These parsers are still
/// defensive: unknown action types are kept as data and ignored by the runner,
/// never thrown on.
library;

class AssistantAction {
  const AssistantAction(this.type, this.data);

  final String type;
  final Map<String, dynamic> data;

  factory AssistantAction.fromJson(Map<String, dynamic> json) {
    return AssistantAction((json['type'] as String?) ?? '', json);
  }

  String? get route => data['route'] as String?;
}

/// A write the AI proposed. Nothing happens until the user taps Confirm.
class PendingAction {
  const PendingAction({
    required this.actionId,
    required this.kind,
    required this.summary,
    this.expiresAt,
    this.details = const <String, String>{},
  });

  final String actionId;
  final String kind;
  final String summary;
  final DateTime? expiresAt;

  /// Backend-generated key facts (cargo, route, estimated price...).
  final Map<String, String> details;

  factory PendingAction.fromJson(Map<String, dynamic> json) {
    final Object? rawDetails = json['details'];
    final Map<String, String> details = <String, String>{};
    if (rawDetails is Map<String, dynamic>) {
      rawDetails.forEach((String key, Object? value) {
        if (value != null) details[key] = value.toString();
      });
    }
    return PendingAction(
      actionId: json['action_id'] as String,
      kind: (json['kind'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      expiresAt: DateTime.tryParse((json['expires_at'] as String?) ?? ''),
      details: details,
    );
  }

  String get title => switch (kind) {
        'create_shipment' => 'Confirm freight request',
        'cancel_shipment' => 'Confirm cancellation',
        'claim_load' => 'Confirm load claim',
        'register_vehicle' => 'Confirm vehicle registration',
        'optimize_routes' => 'Confirm route optimization',
        'trip_progress' => 'Confirm trip update',
        _ => 'Confirm action',
      };
}

class AssistantReply {
  const AssistantReply({
    required this.messageId,
    required this.reply,
    this.language,
    this.actions = const <AssistantAction>[],
    this.pending,
    this.missingFields = const <String>[],
  });

  final String messageId;
  final String reply;
  final String? language;
  final List<AssistantAction> actions;
  final PendingAction? pending;
  final List<String> missingFields;

  factory AssistantReply.fromJson(Map<String, dynamic> json) {
    final List<AssistantAction> actions = <AssistantAction>[];
    final Object? rawActions = json['actions'];
    if (rawActions is List<dynamic>) {
      for (final Object? item in rawActions) {
        if (item is Map<String, dynamic>) actions.add(AssistantAction.fromJson(item));
      }
    }
    final Object? rawPending = json['pending_action'];
    final Object? rawMissing = json['missing_fields'];
    return AssistantReply(
      messageId: (json['message_id'] as String?) ?? '',
      reply: (json['reply'] as String?) ?? '',
      language: json['language'] as String?,
      actions: actions,
      pending: rawPending is Map<String, dynamic> ? PendingAction.fromJson(rawPending) : null,
      missingFields: rawMissing is List<dynamic>
          ? rawMissing.whereType<String>().toList()
          : const <String>[],
    );
  }
}

class AssistantSessionInfo {
  const AssistantSessionInfo({
    required this.sessionId,
    required this.greeting,
    required this.suggestedPrompts,
    required this.writesEnabled,
  });

  final String sessionId;
  final String greeting;
  final List<String> suggestedPrompts;
  final bool writesEnabled;

  factory AssistantSessionInfo.fromJson(Map<String, dynamic> json) {
    final Object? prompts = json['suggested_prompts'];
    return AssistantSessionInfo(
      sessionId: json['session_id'] as String,
      greeting: (json['greeting'] as String?) ?? '',
      suggestedPrompts: prompts is List<dynamic>
          ? prompts.whereType<String>().toList()
          : const <String>[],
      writesEnabled: (json['writes_enabled'] as bool?) ?? true,
    );
  }
}

class ConfirmResult {
  const ConfirmResult({
    required this.ok,
    required this.status,
    this.navigate,
    this.refresh = const <String>[],
  });

  final bool ok;
  final String status;

  /// Route to open the created record (already allow-listed by the backend).
  final String? navigate;
  final List<String> refresh;

  factory ConfirmResult.fromJson(Map<String, dynamic> json) {
    final Object? refresh = json['refresh'];
    return ConfirmResult(
      ok: (json['ok'] as bool?) ?? false,
      status: (json['status'] as String?) ?? '',
      navigate: json['navigate'] as String?,
      refresh: refresh is List<dynamic> ? refresh.whereType<String>().toList() : const <String>[],
    );
  }
}

enum ChatRole { user, assistant }

enum PendingStatus { waiting, working, confirmed, cancelled, failed }

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    this.isError = false,
    this.isReply = false,
    this.pending,
    this.pendingStatus = PendingStatus.waiting,
    this.pendingNote,
    this.openRoute,
    this.formFilled = 0,
  });

  final String id;
  final ChatRole role;
  final String text;
  final bool isError;
  final bool isReply;
  final PendingAction? pending;
  final PendingStatus pendingStatus;
  final String? pendingNote;

  /// Where to open the record this message's action created (backend allow-listed).
  final String? openRoute;

  /// How many form fields this reply filled in (shown as a small chip).
  final int formFilled;

  ChatMessage copyWith({PendingStatus? pendingStatus, String? pendingNote, String? openRoute}) {
    return ChatMessage(
      id: id,
      role: role,
      text: text,
      isError: isError,
      isReply: isReply,
      pending: pending,
      pendingStatus: pendingStatus ?? this.pendingStatus,
      pendingNote: pendingNote ?? this.pendingNote,
      openRoute: openRoute ?? this.openRoute,
      formFilled: formFilled,
    );
  }
}

/// Languages offered in the picker. The AI answers in whatever language the
/// user writes; this only chooses the speech-recognition locale.
class AssistantLanguage {
  const AssistantLanguage(this.code, this.label, this.confirmWord);

  /// BCP-47 as sent to the backend, e.g. `hi-IN`.
  final String code;
  final String label;
  final String confirmWord;

  /// Locale id format used by the speech plugins, e.g. `hi_IN`.
  String get speechLocale => code.replaceAll('-', '_');

  static const List<AssistantLanguage> all = <AssistantLanguage>[
    AssistantLanguage('hi-IN', 'हिन्दी', 'पुष्टि करें'),
    AssistantLanguage('kn-IN', 'ಕನ್ನಡ', 'ದೃಢೀಕರಿಸಿ'),
    AssistantLanguage('en-IN', 'English', 'confirm'),
    AssistantLanguage('mr-IN', 'मराठी', 'पुष्टी करा'),
    AssistantLanguage('ta-IN', 'தமிழ்', 'உறுதிப்படுத்து'),
    AssistantLanguage('te-IN', 'తెలుగు', 'నిర్ధారించండి'),
    AssistantLanguage('bn-IN', 'বাংলা', 'নিশ্চিত করুন'),
    AssistantLanguage('gu-IN', 'ગુજરાતી', 'પુષ્ટિ કરો'),
    AssistantLanguage('ml-IN', 'മലയാളം', 'സ്ഥിരീകരിക്കുക'),
    AssistantLanguage('pa-IN', 'ਪੰਜਾਬੀ', 'ਪੁਸ਼ਟੀ ਕਰੋ'),
    AssistantLanguage('ur-IN', 'اردو', 'تصدیق کریں'),
  ];

  bool isConfirmation(String text) {
    final normalized = text.trim().toLowerCase().replaceFirst(RegExp(r'[.!?।؟]+$'), '');
    return normalized == confirmWord || normalized == 'confirm';
  }

  static AssistantLanguage byCode(String code) {
    for (final AssistantLanguage language in all) {
      if (language.code == code) return language;
    }
    return all.first;
  }
}
