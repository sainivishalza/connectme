import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

class ScamSignalInfo {
  const ScamSignalInfo(this.code, this.text);
  final String code;
  final String text;
}

/// The AI service's second opinion on a few shared lines.
class ScamCheckResult {
  const ScamCheckResult({required this.risk, required this.advice, this.signals = const []});
  final String risk; // low | medium | high
  final String advice;
  final List<ScamSignalInfo> signals;

  factory ScamCheckResult.fromJson(Map<String, dynamic> j) => ScamCheckResult(
    risk: jsonString(j['risk']),
    advice: jsonString(j['advice']),
    signals: jsonMaps(j['signals']).map((s) => ScamSignalInfo(jsonString(s['code']), jsonString(s['text']))).toList(),
  );
}

class ScamCheckRepository {
  ScamCheckRepository(this._api);
  final ApiClient _api;

  /// Sends only the lines given, once, for this check. [lines] are (fromMe, text).
  Future<ScamCheckResult> check(String convId, List<({bool fromMe, String text})> lines) async => ScamCheckResult.fromJson(
    await _api.postMap('/scamcheck/$convId', body: {
      'lines': [for (final l in lines) {'who': l.fromMe ? 'me' : 'other', 'text': l.text}],
    }),
  );
}

final scamCheckRepositoryProvider = Provider<ScamCheckRepository>((ref) => ScamCheckRepository(ref.watch(apiClientProvider)));
