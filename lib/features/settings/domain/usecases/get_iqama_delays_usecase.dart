import 'package:shared_preferences/shared_preferences.dart';

class GetIqamaDelaysUseCase {
  static Future<Map<String, int>>? _sharedDelaysFuture;

  /// Returns a shared Future for UI widgets so parent rebuilds or remounts
  /// do not re-query [SharedPreferences] repeatedly.
  static Future<Map<String, int>> getSharedFuture() {
    return _sharedDelaysFuture ??= GetIqamaDelaysUseCase().execute();
  }

  /// Clears the cached UI delays future after settings updates.
  static void invalidateSharedCache() {
    _sharedDelaysFuture = null;
  }

  Future<Map<String, int>> execute() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'fajr': prefs.getInt('iqama_fajr') ?? 25,
      'dhuhr': prefs.getInt('iqama_dhuhr') ?? 15,
      'asr': prefs.getInt('iqama_asr') ?? 15,
      'maghrib': prefs.getInt('iqama_maghrib') ?? 10,
      'isha': prefs.getInt('iqama_isha') ?? 15,
    };
  }
}
