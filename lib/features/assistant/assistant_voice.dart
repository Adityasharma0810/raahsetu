import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Device speech-to-text / text-to-speech. Audio never leaves the phone for
/// recognition (Android may use Google's service); only the text transcript is
/// sent to the backend. Every call is guarded: a missing language pack or
/// permission must never crash the chat.
class AssistantVoice {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttReady = false;

  bool get isListening => _stt.isListening;

  /// Returns false when the phone has no recogniser or permission is denied.
  Future<bool> init({void Function(String status)? onStatus}) async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(onStatus: onStatus, onError: (Object _) {});
    } on Object {
      _sttReady = false;
    }
    return _sttReady;
  }

  /// Whether the phone has a recognition voice for e.g. `hi_IN`.
  Future<bool> supports(String speechLocale) async {
    try {
      final List<LocaleName> locales = await _stt.locales();
      String norm(String id) => id.replaceAll('-', '_').toLowerCase();
      return locales.any((LocaleName l) => norm(l.localeId) == norm(speechLocale));
    } on Object {
      return true; // unknown: let the recogniser try
    }
  }

  Future<void> listen({
    required String speechLocale,
    required void Function(String text, bool isFinal, double confidence) onResult,
  }) async {
    await stopSpeaking();
    await _stt.listen(
      onResult: (SpeechRecognitionResult r) =>
          onResult(r.recognizedWords, r.finalResult, r.confidence),
      listenOptions: SpeechListenOptions(
        localeId: speechLocale,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> stopListening() async {
    try {
      await _stt.stop();
    } on Object {
      // ignore
    }
  }

  Future<void> speak(String text, String locale) async {
    try {
      await _tts.setLanguage(locale);
      await _tts.speak(text);
    } on Object {
      // No TTS voice for this language: stay silent, text is still shown.
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } on Object {
      // ignore
    }
  }

  Future<void> dispose() async {
    try {
      await _stt.cancel();
    } on Object {
      // ignore
    }
    await stopSpeaking();
  }
}
