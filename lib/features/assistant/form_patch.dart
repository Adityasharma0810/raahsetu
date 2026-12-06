import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Field values the assistant wants placed into an open form.
///
/// The backend has already validated and coerced the values (location ids,
/// `YYYY-MM-DD` dates, enum names). The form still re-validates on its own
/// and never accepts `terms.accepted` from a patch.
class FormPatch {
  const FormPatch({
    required this.form,
    required this.fields,
    required this.nonce,
    this.step,
    this.highlight = const <String>[],
  });

  final String form;
  final Map<String, dynamic> fields;
  final int? step;
  final List<String> highlight;

  /// Unique per patch so a form never applies the same patch twice.
  final int nonce;

  static FormPatch? fromAction(Map<String, dynamic> data) {
    final Object? fields = data['fields'];
    final Object? form = data['form'];
    if (form is! String || fields is! Map<String, dynamic> || fields.isEmpty) return null;
    final Object? step = data['step'];
    final Object? highlight = data['highlight'];
    return FormPatch(
      form: form,
      fields: Map<String, dynamic>.of(fields),
      step: step is int ? step : null,
      highlight: highlight is List<dynamic> ? highlight.whereType<String>().toList() : const <String>[],
      nonce: DateTime.now().microsecondsSinceEpoch,
    );
  }
}

/// Written by the assistant, consumed (and cleared) by the matching form.
final StateProvider<FormPatch?> assistantFormPatchProvider =
    StateProvider<FormPatch?>((Ref ref) => null);

/// Lets the open form describe itself to the assistant on each message.
///
/// A plain static holder (not a provider) so a form can register and clear it
/// in `initState` / `dispose` without touching provider state mid-build.
abstract final class AssistantFormRegistry {
  static String? formId;
  static Map<String, dynamic> Function()? snapshot;

  static void register(String id, Map<String, dynamic> Function() read) {
    formId = id;
    snapshot = read;
  }

  static void unregister(String id) {
    if (formId == id) {
      formId = null;
      snapshot = null;
    }
  }
}
