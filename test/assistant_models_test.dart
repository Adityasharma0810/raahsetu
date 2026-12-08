import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raahsetu/features/assistant/assistant_models.dart';

// Mirrors the exact JSON the backend returns from POST /api/assistant/chat
// (see backend/tests/test_assistant_api.py).
const String _chatJson = '''
{
  "message_id": "msg_abc123",
  "reply": "ठीक है, 500 किलो टमाटर। कब तक पहुँचाना है?",
  "language": "hi",
  "actions": [
    {"type": "form.patch", "form": "post_request", "mode": "merge", "step": 1,
     "fields": {"cargo.name": "Tomatoes", "cargo.weight_kg": 500.0, "route.pickup": "tumakuru"}},
    {"type": "confirm_action", "action_id": "7b2f", "kind": "create_shipment",
     "summary": "500 kg Tomatoes", "expires_at": "2026-12-06T10:15:00+00:00",
     "details": {"Route": "Tumakuru → Bengaluru", "Estimated price": "₹3,890 (estimate)"}}
  ],
  "pending_action": {"action_id": "7b2f", "kind": "create_shipment", "summary": "500 kg Tomatoes",
     "expires_at": "2026-12-06T10:15:00+00:00",
     "details": {"Route": "Tumakuru → Bengaluru", "Estimated price": "₹3,890 (estimate)"}},
  "missing_fields": ["route.deadline"],
  "confidence": null,
  "usage": {"latency_ms": 812}
}
''';

void main() {
  group('AssistantReply', () {
    test('parses the backend envelope including Hindi text', () {
      final AssistantReply reply =
          AssistantReply.fromJson(jsonDecode(_chatJson) as Map<String, dynamic>);
      expect(reply.reply, startsWith('ठीक है'));
      expect(reply.language, 'hi');
      expect(reply.actions.map((AssistantAction a) => a.type), <String>['form.patch', 'confirm_action']);
      expect(reply.missingFields, <String>['route.deadline']);
      expect(reply.pending, isNotNull);
      expect(reply.pending!.actionId, '7b2f');
      expect(reply.pending!.title, 'Confirm freight request');
      expect(reply.pending!.details['Route'], 'Tumakuru → Bengaluru');
      expect(reply.pending!.expiresAt, isNotNull);
    });

    test('tolerates missing and unknown fields without throwing', () {
      final AssistantReply reply = AssistantReply.fromJson(<String, dynamic>{
        'reply': 'hi',
        'actions': <dynamic>[
          <String, dynamic>{'type': 'something_new'},
          'not an object',
          42,
        ],
        'pending_action': 'garbage',
      });
      expect(reply.actions.length, 1);
      expect(reply.pending, isNull);
      expect(reply.missingFields, isEmpty);
    });
  });

  group('ConfirmResult', () {
    test('reads navigate and refresh', () {
      final ConfirmResult result = ConfirmResult.fromJson(<String, dynamic>{
        'ok': true,
        'status': 'executed',
        'navigate': '/requester/request/abc',
        'refresh': <String>['shipments'],
      });
      expect(result.ok, isTrue);
      expect(result.navigate, '/requester/request/abc');
      expect(result.refresh, <String>['shipments']);
    });

    test('a failed result is not ok', () {
      expect(ConfirmResult.fromJson(<String, dynamic>{'status': 'failed'}).ok, isFalse);
    });
  });

  group('AssistantLanguage', () {
    test('maps to speech locale ids and falls back to Hindi', () {
      expect(AssistantLanguage.byCode('kn-IN').speechLocale, 'kn_IN');
      expect(AssistantLanguage.byCode('xx-XX').code, 'hi-IN');
    });

    test('matches a complete localized confirmation phrase', () {
      final language = AssistantLanguage.byCode('bn-IN');
      expect(language.speechLocale, 'bn_IN');
      expect(language.isConfirmation('নিশ্চিত করুন।'), isTrue);
      expect(language.isConfirmation('Do not confirm'), isFalse);
      expect(language.isConfirmation('confirm another action'), isFalse);
    });
  });
}
