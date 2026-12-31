import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hafiz_al_ahd/app/app_navigator.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/features/azkar/data/datasources/azkar_local_data_source.dart';
import 'package:hafiz_al_ahd/features/azkar/data/repositories/azkar_repository_impl.dart';
import 'package:hafiz_al_ahd/features/azkar/domain/entities/azkar_item.dart';
import 'package:hafiz_al_ahd/features/azkar/domain/usecases/get_azkar_usecase.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/screens/azkar_list_screen.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/screens/misbaha_screen.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_ward_type.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/services/focus_session_coordinator.dart';
import 'package:hafiz_al_ahd/features/quran/presentation/screens/quran_screen.dart';

/// Centralized deep-link navigator for Focus Mode wards.
/// Routes incoming ward intents directly to the target destination screen
/// (QuranScreen for Quran wards, AzkarListScreen for Morning/Evening Azkar,
/// or MisbahaScreen fallback), and queues cold-start deep links while
/// SplashScreen is active.
class FocusDeepLinkManager {
  static bool _isNavigating = false;
  static bool _isSplashActive = false;
  static ({String wardTitle, FocusWardType? wardType})? _queuedTarget;
  static String? _lastDispatchedKey;
  static DateTime? _lastDispatchedAt;
  static Map<String, List<AzkarItem>>? _cachedAzkarMap;
  static const Duration _dedupWindow = Duration(milliseconds: 1200);

  static const String _morningAzkarCategory = 'أذكار الصباح';
  static const String _eveningAzkarCategory = 'أذكار المساء';

  /// Marks SplashScreen as currently covering the root Navigator so incoming
  /// deep links are deferred instead of wiped out by Splash `pushReplacement`.
  static void markSplashActive() {
    _isSplashActive = true;
  }

  /// Clears active Splash state if SplashScreen is disposed without completing
  /// its transition to Home (for example during widget test teardown).
  static void clearSplashStateIfDisposedEarly() {
    _isSplashActive = false;
    _queuedTarget = null;
  }

  /// Signals that Home has replaced SplashScreen and flushes any queued
  /// cold-start deep link on top of Home at most once.
  static Future<void> markHomeReady() async {
    _isSplashActive = false;
    final pending = _queuedTarget;
    _queuedTarget = null;
    if (pending != null) {
      await _dispatchNavigation(
        pending.wardTitle,
        wardType: pending.wardType,
      );
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _isNavigating = false;
    _isSplashActive = false;
    _queuedTarget = null;
    _lastDispatchedKey = null;
    _lastDispatchedAt = null;
    _cachedAzkarMap = null;
  }

  /// Parses a native `wardType` string (including Kotlin `morningAdhkar` /
  /// `eveningAdhkar` spellings) into [FocusWardType].
  static FocusWardType? parseWardType(String? raw) {
    if (raw == null) return null;
    switch (raw.trim().toLowerCase()) {
      case 'quranreading':
      case 'quran_reading':
      case 'quran':
        return FocusWardType.quranReading;
      case 'morningazkar':
      case 'morningadhkar':
      case 'morning_azkar':
      case 'morning_adhkar':
      case 'morning':
        return FocusWardType.morningAzkar;
      case 'eveningazkar':
      case 'eveningadhkar':
      case 'evening_azkar':
      case 'evening_adhkar':
      case 'evening':
        return FocusWardType.eveningAzkar;
      case 'postprayerazkar':
      case 'postprayeradhkar':
      case 'post_prayer':
      case 'postprayer':
        return FocusWardType.postPrayerAzkar;
      case 'custom':
        return FocusWardType.custom;
      default:
        return null;
    }
  }

  /// Resolves effective ward type in priority order:
  /// 1. Explicit [explicitWardType]
  /// 2. Active session's wardType from [FocusSessionCoordinator]
  /// 3. Keyword fallback from [wardTitle]
  static FocusWardType resolveEffectiveWardType(
    String wardTitle, {
    FocusWardType? explicitWardType,
  }) {
    if (explicitWardType != null) {
      return explicitWardType;
    }

    if (sl.isRegistered<FocusSessionCoordinator>()) {
      final sessionState = sl<FocusSessionCoordinator>().state;
      if ((sessionState.isActive || sessionState.isSnoozed) &&
          sessionState.wardType != FocusWardType.custom) {
        return sessionState.wardType;
      }
    }

    final normalized = wardTitle.trim().toLowerCase();
    if (normalized.contains('قرآن') ||
        normalized.contains('مصحف') ||
        normalized.contains('quran') ||
        normalized.contains('سورة') ||
        normalized.contains('كهف') ||
        normalized.contains('تلاوة')) {
      return FocusWardType.quranReading;
    }
    if (normalized.contains('صباح')) {
      return FocusWardType.morningAzkar;
    }
    if (normalized.contains('مساء')) {
      return FocusWardType.eveningAzkar;
    }
    if (normalized.contains('صلاة')) {
      return FocusWardType.postPrayerAzkar;
    }
    return FocusWardType.custom;
  }

  /// Routes to the matching ward screen based on [wardType] / [wardTitle],
  /// or queues the target until Home mounts if SplashScreen is active.
  static Future<void> navigateToWard(
    String wardTitle, {
    FocusWardType? wardType,
  }) async {
    if (_isSplashActive) {
      _queuedTarget = (wardTitle: wardTitle, wardType: wardType);
      return;
    }
    await _dispatchNavigation(wardTitle, wardType: wardType);
  }

  static Future<void> _dispatchNavigation(
    String wardTitle, {
    FocusWardType? wardType,
  }) async {
    if (_isNavigating) return;

    final effectiveWardType = resolveEffectiveWardType(
      wardTitle,
      explicitWardType: wardType,
    );
    final dedupKey = '${effectiveWardType.name}:${wardTitle.trim()}';
    final now = DateTime.now();
    if (_lastDispatchedKey == dedupKey &&
        _lastDispatchedAt != null &&
        now.difference(_lastDispatchedAt!) < _dedupWindow) {
      return;
    }

    _isNavigating = true;
    try {
      final navState = navigatorKey.currentState;
      if (navState == null || !navState.mounted) return;

      _lastDispatchedKey = dedupKey;
      _lastDispatchedAt = now;

      // 1. Quran reading ward routing
      if (effectiveWardType == FocusWardType.quranReading) {
        unawaited(
          navState.push(
            MaterialPageRoute(builder: (_) => const QuranScreen()),
          ),
        );
        return;
      }

      // 2. Morning & Evening Azkar -> AzkarListScreen directly
      if (effectiveWardType == FocusWardType.morningAzkar) {
        final azkarList = await _loadAzkarForCategory(_morningAzkarCategory);
        if (!navState.mounted) return;
        if (azkarList != null && azkarList.isNotEmpty) {
          unawaited(
            navState.push(
              MaterialPageRoute(
                builder: (_) => AzkarListScreen(
                  categoryTitle: _morningAzkarCategory,
                  azkarList: azkarList,
                ),
              ),
            ),
          );
        } else {
          unawaited(
            navState.push(
              MaterialPageRoute(builder: (_) => const MisbahaScreen()),
            ),
          );
        }
        return;
      }

      if (effectiveWardType == FocusWardType.eveningAzkar) {
        final azkarList = await _loadAzkarForCategory(_eveningAzkarCategory);
        if (!navState.mounted) return;
        if (azkarList != null && azkarList.isNotEmpty) {
          unawaited(
            navState.push(
              MaterialPageRoute(
                builder: (_) => AzkarListScreen(
                  categoryTitle: _eveningAzkarCategory,
                  azkarList: azkarList,
                ),
              ),
            ),
          );
        } else {
          unawaited(
            navState.push(
              MaterialPageRoute(builder: (_) => const MisbahaScreen()),
            ),
          );
        }
        return;
      }

      // 3. Other Azkar / custom fallback -> MisbahaScreen
      final normalized = wardTitle.trim().toLowerCase();
      String? matchedCategory;
      if (effectiveWardType == FocusWardType.postPrayerAzkar ||
          normalized.contains('صلاة')) {
        matchedCategory = 'أذكار بعد السلام من الصلاة المفروضة';
      } else if (normalized.contains('نوم')) {
        matchedCategory = 'أذكار النوم';
      } else if (normalized.contains('استيقاظ')) {
        matchedCategory = 'أذكار الاستيقاظ';
      } else if (normalized.contains('تسابيح') || normalized.contains('تسبيح')) {
        matchedCategory = 'تسابيح';
      }

      final azkarList = await _loadAzkarForCategory(matchedCategory ?? wardTitle);
      if (!navState.mounted) return;

      if (azkarList != null && azkarList.isNotEmpty) {
        unawaited(
          navState.push(
            MaterialPageRoute(
              builder: (_) => MisbahaScreen(dynamicAzkarList: azkarList),
            ),
          ),
        );
      } else {
        unawaited(
          navState.push(
            MaterialPageRoute(builder: (_) => const MisbahaScreen()),
          ),
        );
      }
    } catch (_) {
      // Prevent unhandled navigation exceptions
    } finally {
      _isNavigating = false;
    }
  }

  static Future<List<AzkarItem>?> _loadAzkarForCategory(String targetCategory) async {
    try {
      Map<String, List<AzkarItem>>? azkarMap = _cachedAzkarMap;
      if (azkarMap == null) {
        final useCase = GetAzkarUseCase(
          AzkarRepositoryImpl(localDataSource: AzkarLocalDataSourceImpl()),
        );
        final result = await useCase();
        azkarMap = result.fold((_) => null, (map) => map);
        if (azkarMap != null) {
          _cachedAzkarMap = azkarMap;
        }
      }
      if (azkarMap == null) return null;

      // Exact match first
      if (azkarMap.containsKey(targetCategory)) {
        return azkarMap[targetCategory];
      }
      // Partial search match
      for (final entry in azkarMap.entries) {
        if (entry.key.contains(targetCategory) ||
            targetCategory.contains(entry.key)) {
          return entry.value;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
