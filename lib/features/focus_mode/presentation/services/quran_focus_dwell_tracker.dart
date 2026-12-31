import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../../../core/DI/service_locator.dart';
import '../../domain/ports/quran_reading_completion_port.dart';

/// Tracks user dwell time on individual Quran pages in a lifecycle-aware manner.
///
/// Implements real-time page reading tracking:
/// - Accumulates genuine time while app is foregrounded.
/// - Flushes dwell in real time via an active timer and upon page turns or dispose.
class QuranFocusDwellTracker {
  final QuranReadingCompletionPort _port;
  final Duration minimumDwellThreshold;
  final DateTime Function() _now;

  int? _currentPage;
  DateTime? _pageStartTime;
  bool _isAppActive;
  Timer? _dwellTimer;

  QuranFocusDwellTracker({
    QuranReadingCompletionPort? port,
    this.minimumDwellThreshold = const Duration(seconds: 20),
    DateTime Function()? now,
  })  : _port = port ?? (sl.isRegistered<QuranReadingCompletionPort>() ? sl<QuranReadingCompletionPort>() : _NoOpQuranPort()),
        _now = now ?? DateTime.now,
        _isAppActive = true;

  int? get currentPage => _currentPage;
  bool get isAppActive => _isAppActive;

  void _scheduleDwellTimer([Duration? overrideDelay]) {
    _dwellTimer?.cancel();
    if (!_isAppActive || _currentPage == null || _pageStartTime == null) {
      return;
    }
    final delay = overrideDelay ??
        (minimumDwellThreshold > Duration.zero
            ? minimumDwellThreshold
            : const Duration(milliseconds: 300));
    _dwellTimer = Timer(delay, _onDwellTimerFired);
  }

  void _onDwellTimerFired() {
    if (_currentPage == null || _pageStartTime == null || !_isAppActive) {
      return;
    }
    final elapsed = _now().difference(_pageStartTime!);
    if (elapsed < minimumDwellThreshold) {
      final remaining = minimumDwellThreshold - elapsed;
      _scheduleDwellTimer(
        remaining > Duration.zero ? remaining : const Duration(milliseconds: 1),
      );
      return;
    }
    _flushCurrentPageDwell();
  }

  /// Called whenever a Quran page becomes visible (initial load, swipe, jump).
  void onPageBecameVisible(int pageNumber) {
    if (_currentPage == pageNumber &&
        _pageStartTime != null &&
        _isAppActive &&
        (_dwellTimer?.isActive ?? false)) {
      return;
    }
    _flushCurrentPageDwell();
    _currentPage = pageNumber;
    _pageStartTime = _isAppActive ? _now() : null;

    if (_isAppActive) {
      _scheduleDwellTimer();
    } else {
      _dwellTimer?.cancel();
    }
  }

  /// Called when the application lifecycle state changes.
  void onAppLifecycleChanged(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppActive = true;
      if (_currentPage != null) {
        _pageStartTime = _now();
        _scheduleDwellTimer();
      }
    } else {
      _dwellTimer?.cancel();
      // Backgrounded, paused, hidden, or inactive
      if (_isAppActive) {
        _flushCurrentPageDwell();
      }
      _isAppActive = false;
      _pageStartTime = null;
    }
  }

  /// Disposes the tracker and flushes any active dwell time.
  void dispose() {
    _dwellTimer?.cancel();
    _flushCurrentPageDwell();
    _currentPage = null;
    _pageStartTime = null;
  }

  void _flushCurrentPageDwell() {
    if (_currentPage == null || _pageStartTime == null || !_isAppActive) {
      return;
    }

    final duration = _now().difference(_pageStartTime!);
    if (duration >= minimumDwellThreshold) {
      _port.recordPageDwell(
        pageNumber: _currentPage!,
        timeSpent: duration,
      );
      _pageStartTime = _now();
    }
  }
}

class _NoOpQuranPort implements QuranReadingCompletionPort {
  @override
  Stream<Never> get onPageRead => const Stream.empty();

  @override
  Stream<Never> get onGoalCompleted => const Stream.empty();

  @override
  void recordPageDwell({required int pageNumber, required Duration timeSpent}) {}

  @override
  void dispatchGoalCompleted(event) {}

  @override
  void dispose() {}
}
