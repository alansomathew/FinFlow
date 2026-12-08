import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import '../features/sms/domain/sms_patterns.dart';
import '../utils/sms_parser.dart';

/// Settings that change without an app update, from Firebase Remote
/// Config (step 7.2):
/// - `sms_patterns`: the bank SMS pattern set (JSON, see
///   docs/sms_patterns.md). Used only when valid and not older than the
///   bundled set; clearing it rolls back to the bundled set.
/// - `ai_models`: Gemini models for the money coach, newest first, comma
///   separated (e.g. `gemini-4-hydrogen, gemini-3.8-flash`).
/// Fetched at most every 12 hours; the last fetched values are used
/// offline. Never throws: without Remote Config the bundled values apply.
class RemoteSettings {
  const RemoteSettings._();

  static const smsPatternsKey = 'sms_patterns';
  static const aiModelsKey = 'ai_models';

  /// Gemini models from Remote Config, or null to use the app's own list.
  static List<String>? aiModels;

  static Future<void> start() async {
    try {
      final rc = FirebaseRemoteConfig.instance;
      await rc.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),
          minimumFetchInterval: const Duration(hours: 12),
        ),
      );
      await rc.setDefaults(const {smsPatternsKey: '', aiModelsKey: ''});
      apply(
        smsPatterns: rc.getString(smsPatternsKey),
        models: rc.getString(aiModelsKey),
      );
      await rc.fetchAndActivate();
      apply(
        smsPatterns: rc.getString(smsPatternsKey),
        models: rc.getString(aiModelsKey),
      );
    } catch (e) {
      debugPrint('Remote Config not loaded: $e');
    }
  }

  /// Uses the given values (also the test seam).
  static void apply({String? smsPatterns, String? models}) {
    SmsParser.patterns = SmsPatternSet.choose(smsPatterns);
    aiModels = parseModelList(models);
  }
}

/// Model names from a comma or newline separated list; null when empty or
/// none look like Gemini model ids.
List<String>? parseModelList(String? raw) {
  if (raw == null) return null;
  final names = [
    for (final part in raw.split(RegExp(r'[,\n]')))
      if (RegExp(r'^gemini-[a-z0-9.\-]+$').hasMatch(part.trim().toLowerCase()))
        part.trim().toLowerCase(),
  ];
  return names.isEmpty ? null : names;
}
