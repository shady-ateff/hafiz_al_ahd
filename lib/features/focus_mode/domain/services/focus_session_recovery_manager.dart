import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/DI/service_locator.dart';
import '../entities/focus_enforcement_operation.dart';
import '../entities/focus_enforcement_status.dart';
import '../entities/focus_session_progress.dart';
import '../entities/focus_session_state.dart';
import '../entities/focus_session_status.dart';
import '../entities/focus_ward_type.dart';
import '../entities/quran_reading_goal.dart';
import '../ports/focus_enforcement_port.dart';
import '../repositories/focus_session_repository.dart';

enum FocusRecoveryAction {
  idle,
  resumed,
  adopted,
  enforcementRestored,
  conflictResolved,
  orphanedStopped,
  pendingOperationsProcessed,
}

class FocusRecoveryResult {
  final FocusRecoveryAction action;
  final FocusSessionState? session;
  final FocusSessionProgress? progress;
  final String? message;

  const FocusRecoveryResult({
    required this.action,
    this.session,
    this.progress,
    this.message,
  });

  factory FocusRecoveryResult.idle() =>
      const FocusRecoveryResult(action: FocusRecoveryAction.idle);

  factory FocusRecoveryResult.resumed({
    required FocusSessionState session,
    FocusSessionProgress? progress,
  }) =>
      FocusRecoveryResult(
        action: FocusRecoveryAction.resumed,
        session: session,
        progress: progress,
        message: 'Active session successfully restored with matching native state.',
      );

  factory FocusRecoveryResult.adopted({
    required FocusSessionState session,
    FocusSessionProgress? progress,
  }) =>
      FocusRecoveryResult(
        action: FocusRecoveryAction.adopted,
        session: session,
        progress: progress,
        message: 'Active native session adopted into Dart repository and state.',
      );

  factory FocusRecoveryResult.enforcementRestored({
    required FocusSessionState session,
    FocusSessionProgress? progress,
  }) =>
      FocusRecoveryResult(
        action: FocusRecoveryAction.enforcementRestored,
        session: session,
        progress: progress,
        message: 'Active session preserved; native enforcement re-established.',
      );

  factory FocusRecoveryResult.conflictResolved({
    required FocusSessionState session,
  }) =>
      FocusRecoveryResult(
        action: FocusRecoveryAction.conflictResolved,
        session: session,
        message: 'Mismatched native session stopped and active session enforcement re-aligned.',
      );

  factory FocusRecoveryResult.orphanedStopped() =>
      const FocusRecoveryResult(
        action: FocusRecoveryAction.orphanedStopped,
        message: 'Orphaned native enforcement safely dismantled.',
      );
}

/// Service in Domain that arbitrates state consistency between SQLite persistence
/// and the Native Android enforcement service upon cold start or process resumption.
class FocusSessionRecoveryManager {
  static const String _masterEnabledKey = 'focus_mode_master_enabled';

  final FocusSessionRepository repository;
  final FocusEnforcementPort enforcementPort;
  final SharedPreferences? prefs;

  const FocusSessionRecoveryManager({
    required this.repository,
    required this.enforcementPort,
    this.prefs,
  });

  Future<bool> _isMasterEnabled() async {
    try {
      final p = prefs ??
          (sl.isRegistered<SharedPreferences>()
              ? sl<SharedPreferences>()
              : await SharedPreferences.getInstance());
      return p.getBool(_masterEnabledKey) ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<int> _getQuranGoalPages() async {
    try {
      final p = prefs ??
          (sl.isRegistered<SharedPreferences>()
              ? sl<SharedPreferences>()
              : await SharedPreferences.getInstance());
      final pages = p.getInt('focus_quran_target_pages') ?? 2;
      return pages > 0 ? pages : 2;
    } catch (_) {
      return 2;
    }
  }

  FocusWardType _resolveWardType(FocusEnforcementStatus status) {
    final rawType = status.wardType?.trim();
    if (rawType != null && rawType.isNotEmpty) {
      for (final w in FocusWardType.values) {
        if (w.name.toLowerCase() == rawType.toLowerCase()) {
          return w;
        }
      }
    }

    final title = (status.wardTitle ?? '').trim().toLowerCase();
    if (title.contains('قرآن') ||
        title.contains('كهف') ||
        title.contains('مصحف') ||
        title.contains('quran')) {
      return FocusWardType.quranReading;
    }
    if (title.contains('صباح') || title.contains('morning')) {
      return FocusWardType.morningAzkar;
    }
    if (title.contains('مساء') || title.contains('evening')) {
      return FocusWardType.eveningAzkar;
    }
    if (title.contains('صلاة') || title.contains('prayer')) {
      return FocusWardType.postPrayerAzkar;
    }

    final sid = (status.sessionId ?? '').toLowerCase();
    if (sid.contains('quran')) return FocusWardType.quranReading;
    if (sid.contains('morning')) return FocusWardType.morningAzkar;
    if (sid.contains('evening')) return FocusWardType.eveningAzkar;
    if (sid.contains('prayer')) return FocusWardType.postPrayerAzkar;

    return FocusWardType.custom;
  }

  bool _isAdoptableNativeSession(FocusEnforcementStatus status) {
    final sid = status.sessionId?.trim() ?? '';
    final title = status.wardTitle?.trim() ?? '';
    final type = status.wardType?.trim() ?? '';
    return sid.startsWith('sched_') || title.isNotEmpty || type.isNotEmpty;
  }

  Future<bool> _isSessionExplicitlyEnded(String? sessionId) async {
    if (sessionId == null || sessionId.isEmpty) return false;
    final history = await repository.getSessionHistory(limit: 50);
    return history.any((s) => s.sessionId == sessionId && s.isTerminal);
  }

  /// Executes full state reconciliation and pending operations processing.
  Future<FocusRecoveryResult> reconcileAndRecover() async {
    // 1. Process any pending/failed operations first (Crash Consistency)
    await processPendingOperations();

    // 2. Fetch persisted active session, master switch, and live native enforcement status
    final masterEnabled = await _isMasterEnabled();
    final activeSession = await repository.getActiveSession();
    final nativeStatus = await enforcementPort.getEnforcementStatus();

    // 3. Matrix Reconciliation
    if (activeSession != null && (activeSession.isActive || activeSession.isSnoozed)) {
      final progress = await repository.getProgress(activeSession.sessionId);

      if (nativeStatus.isRunning) {
        if (!masterEnabled) {
          await enforcementPort.stopEnforcement();
          return FocusRecoveryResult.orphanedStopped();
        }
        if (nativeStatus.sessionId == activeSession.sessionId) {
          // Healthy Match: sync any native-side snooze updates into Dart DB
          final nativeSnoozeCount =
              (2 - nativeStatus.snoozeRemaining).clamp(0, activeSession.maxSnoozeCount);
          final targetSnoozeCount = nativeSnoozeCount > activeSession.snoozeCount
              ? nativeSnoozeCount
              : activeSession.snoozeCount;
          final targetStatus = nativeStatus.isSnoozed
              ? FocusSessionStatus.snoozed
              : FocusSessionStatus.active;

          var syncedSession = activeSession;
          if (targetSnoozeCount != activeSession.snoozeCount ||
              targetStatus != activeSession.status) {
            syncedSession = activeSession.copyWith(
              snoozeCount: targetSnoozeCount,
              status: targetStatus,
            );
            await repository.saveActiveSession(syncedSession, progress: progress);
          }

          return FocusRecoveryResult.resumed(
            session: syncedSession,
            progress: progress,
          );
        } else {
          // Session ID Mismatch: Native service belongs to an old/different session
          await enforcementPort.stopEnforcement();
          await enforcementPort.startEnforcement(
            sessionId: activeSession.sessionId,
            wardTitle: activeSession.wardType.displayName,
          );
          return FocusRecoveryResult.conflictResolved(session: activeSession);
        }
      } else {
        if (!masterEnabled) {
          return FocusRecoveryResult.idle();
        }
        // Active in DB but Native Service is Stopped (Process death / killed service)
        // We preserve worship continuity: restart native enforcement for active session
        await enforcementPort.startEnforcement(
          sessionId: activeSession.sessionId,
          wardTitle: activeSession.wardType.displayName,
        );
        return FocusRecoveryResult.enforcementRestored(
          session: activeSession,
          progress: progress,
        );
      }
    } else {
      // No active session in DB
      if (!nativeStatus.isRunning) {
        return FocusRecoveryResult.idle();
      }

      if (!masterEnabled ||
          await _isSessionExplicitlyEnded(nativeStatus.sessionId) ||
          !_isAdoptableNativeSession(nativeStatus)) {
        // Master disabled, explicitly completed/cancelled in DB, or unidentifiable ghost
        await enforcementPort.stopEnforcement();
        return FocusRecoveryResult.orphanedStopped();
      }

      // Adopt running native session (e.g. started by FocusAlarmReceiver while Flutter was dead/unhydrated)
      final adoptedSessionId =
          (nativeStatus.sessionId != null && nativeStatus.sessionId!.isNotEmpty)
              ? nativeStatus.sessionId!
              : 'native_${DateTime.now().millisecondsSinceEpoch}';
      final wardType = _resolveWardType(nativeStatus);
      final nativeSnoozeCount = (2 - nativeStatus.snoozeRemaining).clamp(0, 2);
      final adoptedStatus = nativeStatus.isSnoozed
          ? FocusSessionStatus.snoozed
          : FocusSessionStatus.active;
      final quranGoal = wardType == FocusWardType.quranReading
          ? QuranReadingGoal.pageCount(await _getQuranGoalPages())
          : null;

      final adoptedSession = FocusSessionState(
        sessionId: adoptedSessionId,
        wardType: wardType,
        status: adoptedStatus,
        startTime: nativeStatus.startedAt ?? DateTime.now(),
        snoozeCount: nativeSnoozeCount,
        maxSnoozeCount: 2,
        quranGoal: quranGoal,
      );
      final initialProgress = FocusSessionProgress.initial(
        sessionId: adoptedSessionId,
        quranGoal: quranGoal,
      );

      await repository.saveActiveSession(
        adoptedSession,
        progress: initialProgress,
      );

      return FocusRecoveryResult.adopted(
        session: adoptedSession,
        progress: initialProgress,
      );
    }
  }

  /// Processes and retries all pending operations.
  Future<int> processPendingOperations() async {
    final pendingOps = await repository.getPendingEnforcementOperations();
    if (pendingOps.isEmpty) return 0;

    final masterEnabled = await _isMasterEnabled();
    final activeSession = await repository.getActiveSession();
    int processedCount = 0;

    for (final op in pendingOps) {
      bool success = false;
      String? error;

      try {
        switch (op.operationType) {
          case EnforcementOperationType.stop:
            success = await enforcementPort.stopEnforcement();
            break;
          case EnforcementOperationType.start:
            final bool isLinkedLive = activeSession != null &&
                activeSession.sessionId == op.sessionId &&
                (activeSession.isActive || activeSession.isSnoozed) &&
                !activeSession.isTerminal;

            if (!masterEnabled || !isLinkedLive) {
              final reason = !masterEnabled
                  ? 'Cancelled: focus_mode_master_enabled is false'
                  : 'Cancelled: linked session ended or missing';
              await repository.updateEnforcementOperationStatus(
                operationId: op.operationId,
                status: EnforcementOperationStatus.completed,
                error: reason,
              );
              continue;
            }

            success = await enforcementPort.startEnforcement(
              sessionId: op.sessionId,
              wardTitle: activeSession.wardType.displayName,
            );
            break;
          case EnforcementOperationType.snooze:
            success = true;
            break;
        }
      } catch (e) {
        success = false;
        error = e.toString();
      }

      if (success) {
        await repository.deleteEnforcementOperation(op.operationId);
        processedCount++;
      } else {
        await repository.updateEnforcementOperationStatus(
          operationId: op.operationId,
          status: EnforcementOperationStatus.failed,
          error: error ?? 'Enforcement operation returned false',
        );
      }
    }

    return processedCount;
  }
}
