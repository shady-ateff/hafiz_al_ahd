import 'package:flutter_test/flutter_test.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/datasources/focus_session_local_data_source.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/repositories/focus_session_repository_impl.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_enforcement_operation.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_enforcement_status.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_session_state.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_session_status.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_ward_type.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/ports/focus_enforcement_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/services/focus_session_recovery_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingEnforcementPort implements FocusEnforcementPort {
  bool isRunning = false;
  String? activeSessionId;
  String? activeWardTitle;
  String? activeWardType;
  NativeEnforcementState state = NativeEnforcementState.stopped;
  int snoozeRemaining = 2;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<bool> startEnforcement({
    required String sessionId,
    required String wardTitle,
  }) async {
    startCalls++;
    isRunning = true;
    activeSessionId = sessionId;
    activeWardTitle = wardTitle;
    state = NativeEnforcementState.active;
    return true;
  }

  @override
  Future<bool> stopEnforcement() async {
    stopCalls++;
    isRunning = false;
    activeSessionId = null;
    activeWardTitle = null;
    activeWardType = null;
    state = NativeEnforcementState.stopped;
    return true;
  }

  @override
  Future<bool> isEnforcing() async => isRunning;

  @override
  Future<FocusEnforcementStatus> getEnforcementStatus() async {
    return FocusEnforcementStatus(
      isRunning: isRunning,
      sessionId: activeSessionId,
      wardTitle: activeWardTitle,
      wardType: activeWardType,
      snoozeRemaining: snoozeRemaining,
      state: isRunning ? state : NativeEnforcementState.stopped,
    );
  }
}

Future<void> _setMasterSwitch(bool enabled) async {
  SharedPreferences.setMockInitialValues({'focus_mode_master_enabled': enabled});
  final prefs = await SharedPreferences.getInstance();
  if (sl.isRegistered<SharedPreferences>()) {
    await sl.unregister<SharedPreferences>();
  }
  sl.registerSingleton<SharedPreferences>(prefs);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FocusSessionLocalDataSourceImpl localDataSource;
  late FocusSessionRepositoryImpl repository;
  late _RecordingEnforcementPort enforcementPort;
  late FocusSessionRecoveryManager recoveryManager;

  setUp(() {
    localDataSource = FocusSessionLocalDataSourceImpl.inMemory();
    repository = FocusSessionRepositoryImpl(localDataSource: localDataSource);
    enforcementPort = _RecordingEnforcementPort();
    recoveryManager = FocusSessionRecoveryManager(
      repository: repository,
      enforcementPort: enforcementPort,
    );
  });

  tearDown(() async {
    if (sl.isRegistered<SharedPreferences>()) {
      await sl.unregister<SharedPreferences>();
    }
  });

  group('FocusSessionRecoveryManager — T2.0A Guard Tests', () {
    test('doesNotReplayPendingStartOperationWhenMasterSwitchIsDisabled',
        () async {
      await _setMasterSwitch(false);

      final pendingStart = FocusEnforcementOperation(
        operationId: 'op_start_disabled_1',
        sessionId: 'session_disabled_1',
        operationType: EnforcementOperationType.start,
        status: EnforcementOperationStatus.pending,
        createdAt: DateTime.now(),
      );
      await repository.saveEnforcementOperation(pendingStart);

      await recoveryManager.reconcileAndRecover();

      expect(
        enforcementPort.startCalls,
        equals(0),
        reason:
            'Must NOT replay pending start operations when focus_mode_master_enabled is false',
      );
    });

    test('doesNotReplayPendingStartOperationWhenLinkedSessionIsEndedOrMissing',
        () async {
      await _setMasterSwitch(true);

      // Case 1: Linked session is already completed / archived
      final endedSession = FocusSessionState(
        sessionId: 'session_ended_1',
        wardType: FocusWardType.quranReading,
        status: FocusSessionStatus.completed,
        startTime: DateTime.now().subtract(const Duration(minutes: 10)),
        endTime: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      final pendingStartEnded = FocusEnforcementOperation(
        operationId: 'op_start_ended_1',
        sessionId: endedSession.sessionId,
        operationType: EnforcementOperationType.start,
        status: EnforcementOperationStatus.pending,
        createdAt: DateTime.now(),
      );
      await repository.archiveSession(
        endedSession,
        pendingOperation: pendingStartEnded,
      );

      await recoveryManager.reconcileAndRecover();

      expect(
        enforcementPort.startCalls,
        equals(0),
        reason:
            'Must NOT replay pending start operation for a completed/cancelled session',
      );

      // Case 2: Linked session does not exist in DB at all
      final missingRepo = FocusSessionRepositoryImpl(
        localDataSource: FocusSessionLocalDataSourceImpl.inMemory(),
      );
      final missingPort = _RecordingEnforcementPort();
      final missingRecovery = FocusSessionRecoveryManager(
        repository: missingRepo,
        enforcementPort: missingPort,
      );
      await missingRepo.saveEnforcementOperation(
        FocusEnforcementOperation(
          operationId: 'op_start_missing_1',
          sessionId: 'session_does_not_exist',
          operationType: EnforcementOperationType.start,
          status: EnforcementOperationStatus.pending,
          createdAt: DateTime.now(),
        ),
      );

      await missingRecovery.reconcileAndRecover();

      expect(
        missingPort.startCalls,
        equals(0),
        reason:
            'Must NOT replay pending start operation when linked session is missing',
      );
    });

    test('adoptsNativeRunningScheduledSessionInsteadOfStoppingWhenMasterEnabled',
        () async {
      await _setMasterSwitch(true);

      enforcementPort.isRunning = true;
      enforcementPort.activeSessionId = 'sched_default_quran_reading_123';
      enforcementPort.activeWardTitle = 'ورد القرآن الكريم';
      enforcementPort.activeWardType = 'quranReading';
      enforcementPort.state = NativeEnforcementState.snoozed;
      enforcementPort.snoozeRemaining = 1;

      final result = await recoveryManager.reconcileAndRecover();

      expect(
        enforcementPort.stopCalls,
        equals(0),
        reason:
            'Must NEVER kill an active native scheduled session when master is enabled',
      );
      expect(enforcementPort.startCalls, equals(0));
      expect(result.action, equals(FocusRecoveryAction.adopted));
      expect(result.session, isNotNull);
      expect(
        result.session!.sessionId,
        equals('sched_default_quran_reading_123'),
      );
      expect(result.session!.wardType, equals(FocusWardType.quranReading));
      expect(result.session!.status, equals(FocusSessionStatus.snoozed));
      expect(result.session!.snoozeCount, equals(1));

      final persisted = await repository.getActiveSession();
      expect(persisted, isNotNull);
      expect(persisted!.sessionId, equals('sched_default_quran_reading_123'));
      expect(persisted.wardType, equals(FocusWardType.quranReading));
      expect(persisted.status, equals(FocusSessionStatus.snoozed));
    });

    test('stopsNativeRunningSessionIfMasterDisabledOrExplicitlyEndedInDb',
        () async {
      // Subcase A: Master disabled must still stop even a scheduled native session
      await _setMasterSwitch(false);
      enforcementPort.isRunning = true;
      enforcementPort.activeSessionId = 'sched_default_quran_reading_999';
      enforcementPort.activeWardTitle = 'ورد القرآن الكريم';
      enforcementPort.state = NativeEnforcementState.active;

      final disabledResult = await recoveryManager.reconcileAndRecover();
      expect(enforcementPort.stopCalls, equals(1));
      expect(disabledResult.action, equals(FocusRecoveryAction.orphanedStopped));

      // Subcase B: Master enabled, but exact sessionId already completed/cancelled in DB
      await _setMasterSwitch(true);
      final endedSession = FocusSessionState(
        sessionId: 'sched_default_quran_reading_ended',
        wardType: FocusWardType.quranReading,
        status: FocusSessionStatus.completed,
        startTime: DateTime.now().subtract(const Duration(minutes: 15)),
        endTime: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      await repository.archiveSession(endedSession);

      enforcementPort.isRunning = true;
      enforcementPort.activeSessionId = 'sched_default_quran_reading_ended';
      enforcementPort.activeWardTitle = 'ورد القرآن الكريم';
      enforcementPort.state = NativeEnforcementState.active;

      final endedResult = await recoveryManager.reconcileAndRecover();
      expect(enforcementPort.stopCalls, equals(2));
      expect(endedResult.action, equals(FocusRecoveryAction.orphanedStopped));
    });
  });
}
