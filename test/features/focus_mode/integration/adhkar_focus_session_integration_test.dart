import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/core/errors/failure.dart';
import 'package:hafiz_al_ahd/features/azkar/domain/entities/azkar_item.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/cubit/azkar_tracker_cubit.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/screens/azkar_list_screen.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/screens/misbaha_screen.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/widgets/celebration_dialog.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/datasources/focus_session_local_data_source.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/ports/in_memory_adhkar_completion_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/ports/in_memory_quran_reading_completion_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/repositories/focus_session_repository_impl.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_enforcement_status.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_session_status.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_ward_type.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/quran_reading_goal.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/ward_completion_event.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/ports/adhkar_completion_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/ports/focus_enforcement_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/services/focus_session_coordinator.dart';
import 'package:hafiz_al_ahd/features/gamification/data/models/badge_model.dart';
import 'package:hafiz_al_ahd/features/gamification/data/models/user_profile_model.dart';
import 'package:hafiz_al_ahd/features/gamification/domain/repositories/gamification_repository.dart';
import 'package:hafiz_al_ahd/features/gamification/presentation/cubit/gamification_cubit.dart';

class _FakeGamificationRepository implements GamificationRepository {
  UserProfileModel _profile = UserProfileModel();

  @override
  Future<Either<Failure, void>> init() async => const Right(null);

  @override
  Future<Either<Failure, UserProfileModel>> getUserProfile() async =>
      Right(_profile);

  @override
  Future<Either<Failure, void>> saveUserProfile(UserProfileModel profile) async {
    _profile = profile;
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> awardBadge(BadgeModel badge) async =>
      const Right(null);
}

class StubEnforcementPort implements FocusEnforcementPort {
  bool isStopped = false;
  int stopCalls = 0;

  @override
  Future<bool> startEnforcement({
    required String sessionId,
    required String wardTitle,
  }) async =>
      true;

  @override
  Future<bool> stopEnforcement() async {
    stopCalls++;
    isStopped = true;
    return true;
  }

  @override
  Future<bool> isEnforcing() async => !isStopped;

  @override
  Future<FocusEnforcementStatus> getEnforcementStatus() async =>
      FocusEnforcementStatus.stopped();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemoryQuranReadingCompletionPort quranPort;
  late InMemoryAdhkarCompletionPort adhkarPort;
  late StubEnforcementPort enforcementPort;
  late FocusSessionRepositoryImpl sessionRepo;
  late FocusSessionCoordinator coordinator;

  setUp(() {
    quranPort = InMemoryQuranReadingCompletionPort();
    adhkarPort = InMemoryAdhkarCompletionPort();
    enforcementPort = StubEnforcementPort();
    sessionRepo = FocusSessionRepositoryImpl(
      localDataSource: FocusSessionLocalDataSourceImpl.inMemory(),
    );

    coordinator = FocusSessionCoordinator(
      adhkarPort: adhkarPort,
      quranPort: quranPort,
      enforcementPort: enforcementPort,
      repository: sessionRepo,
    );
  });

  tearDown(() {
    coordinator.dispose();
    quranPort.dispose();
    adhkarPort.dispose();
  });

  group('End-to-End Adhkar Session Completion Integration', () {
    test('100% Adhkar category completion completes session, stops shield, and archives atomically', () async {
      // 1. Start Morning Azkar focus session
      await coordinator.startSession(
        sessionId: 'morning_azkar_e2e',
        wardType: FocusWardType.morningAzkar,
      );

      expect(coordinator.state.status, FocusSessionStatus.active);
      expect(coordinator.state.wardType, FocusWardType.morningAzkar);

      // Verify active in repository
      final activeFromDb = await sessionRepo.getActiveSession();
      expect(activeFromDb, isNotNull);
      expect(activeFromDb!.sessionId, 'morning_azkar_e2e');

      // 2. Dispatch 100% category completion event
      adhkarPort.dispatchEvent(
        AdhkarCompletionEvent.completed(
          wardType: FocusWardType.morningAzkar,
          categoryKey: FocusWardType.morningAzkar.categoryKey,
          totalCount: 15,
        ),
      );

      await Future.delayed(const Duration(milliseconds: 50));

      // 3. Coordinator transitioned to completed
      expect(coordinator.state.status, FocusSessionStatus.completed);
      expect(enforcementPort.stopCalls, 1);
      expect(enforcementPort.isStopped, isTrue);

      // 4. ACID storage checks: active is null, history has completed record
      final clearedActive = await sessionRepo.getActiveSession();
      expect(clearedActive, isNull);

      final history = await sessionRepo.getSessionHistory();
      expect(history.length, 1);
      expect(history.first.sessionId, 'morning_azkar_e2e');
      expect(history.first.status, FocusSessionStatus.completed);
    });

    test('Completion event of a different ward does not complete current active session', () async {
      await coordinator.startSession(
        sessionId: 'evening_session',
        wardType: FocusWardType.eveningAzkar,
      );

      // Dispatch morning azkar completion instead of evening
      adhkarPort.dispatchEvent(
        AdhkarCompletionEvent.completed(
          wardType: FocusWardType.morningAzkar,
          categoryKey: FocusWardType.morningAzkar.categoryKey,
          totalCount: 10,
        ),
      );

      await Future.delayed(const Duration(milliseconds: 50));

      // Remains active because ward types do not match
      expect(coordinator.state.status, FocusSessionStatus.active);
      expect(enforcementPort.stopCalls, 0);
    });
  });

  group('UI Screen Ward-Scoped & Non-Empty Guards', () {
    late AzkarTrackerCubit trackerCubit;
    late GamificationCubit gamificationCubit;

    setUpAll(() {
      GoogleFonts.config.allowRuntimeFetching = false;
    });

    setUp(() async {
      await sl.reset();
      sl.registerSingleton<AdhkarCompletionPort>(adhkarPort);
      sl.registerSingleton<FocusSessionCoordinator>(coordinator);
      trackerCubit = AzkarTrackerCubit();
      gamificationCubit = GamificationCubit(
        repository: _FakeGamificationRepository(),
      );
      await gamificationCubit.init();
    });

    tearDown(() async {
      await trackerCubit.close();
      await gamificationCubit.close();
      await sl.reset();
    });

    Widget wrapWithProviders(Widget child) {
      return MultiBlocProvider(
        providers: [
          BlocProvider<AzkarTrackerCubit>.value(value: trackerCubit),
          BlocProvider<GamificationCubit>.value(value: gamificationCubit),
        ],
        child: MaterialApp(home: child),
      );
    }

    testWidgets('Opening AzkarListScreen when category is already completed does NOT complete active Quran or Morning focus session', (tester) async {
      const item = AzkarItem(
        category: 'أذكار الصباح',
        text: 'أصبحنا وأصبح الملك لله',
        description: '',
        reference: '',
        count: 1,
      );
      trackerCubit.incrementZikr(item);

      await coordinator.startSession(
        sessionId: 'active_quran_already_completed_azkar',
        wardType: FocusWardType.quranReading,
        quranGoal: QuranReadingGoal.pageCount(2),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const AzkarListScreen(
            categoryTitle: 'أذكار الصباح',
            azkarList: [item],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(coordinator.state.status, FocusSessionStatus.active);
      expect(coordinator.state.wardType, FocusWardType.quranReading);
      expect(enforcementPort.stopCalls, 0);
    });

    testWidgets('Opening AzkarListScreen with empty list does NOT complete active session', (tester) async {
      await coordinator.startSession(
        sessionId: 'active_morning_empty_list',
        wardType: FocusWardType.morningAzkar,
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const AzkarListScreen(
            categoryTitle: 'أذكار الصباح',
            azkarList: [],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(coordinator.state.status, FocusSessionStatus.active);
      expect(enforcementPort.stopCalls, 0);
    });

    testWidgets('Completing Morning Azkar item in AzkarListScreen does NOT complete active Quran focus session', (tester) async {
      const item = AzkarItem(
        category: 'أذكار الصباح',
        text: 'أصبحنا وأصبح الملك لله',
        description: '',
        reference: '',
        count: 1,
      );

      await coordinator.startSession(
        sessionId: 'active_quran_while_finishing_azkar',
        wardType: FocusWardType.quranReading,
        quranGoal: QuranReadingGoal.pageCount(2),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const AzkarListScreen(
            categoryTitle: 'أذكار الصباح',
            azkarList: [item],
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('أصبحنا وأصبح الملك لله'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(coordinator.state.status, FocusSessionStatus.active);
      expect(coordinator.state.wardType, FocusWardType.quranReading);
      expect(enforcementPort.stopCalls, 0);
    });

    testWidgets('Completing Morning Azkar item in AzkarListScreen completes matching Morning Azkar focus session', (tester) async {
      const item = AzkarItem(
        category: 'أذكار الصباح',
        text: 'أصبحنا وأصبح الملك لله',
        description: '',
        reference: '',
        count: 1,
      );

      await coordinator.startSession(
        sessionId: 'active_morning_session',
        wardType: FocusWardType.morningAzkar,
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const AzkarListScreen(
            categoryTitle: 'أذكار الصباح',
            azkarList: [item],
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('أصبحنا وأصبح الملك لله'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(coordinator.state.status, FocusSessionStatus.completed);
      expect(enforcementPort.stopCalls, 1);
    });

    testWidgets('Finishing a tasbih in MisbahaScreen NEVER cancels active Quran, Morning, or Evening focus sessions', (tester) async {
      const defaults = [
        AzkarItem(category: 'عام', text: 'سبحان الله', description: '', reference: '', count: 33),
        AzkarItem(category: 'عام', text: 'الحمد لله', description: '', reference: '', count: 33),
        AzkarItem(category: 'عام', text: 'الله أكبر', description: '', reference: '', count: 33),
        AzkarItem(category: 'عام', text: 'أستغفر الله', description: '', reference: '', count: 100),
        AzkarItem(category: 'عام', text: 'لا إله إلّا الله', description: '', reference: '', count: 100),
        AzkarItem(category: 'عام', text: 'اللهم صلِّ على محمد', description: '', reference: '', count: 10),
      ];

      for (final ward in const [
        FocusWardType.quranReading,
        FocusWardType.morningAzkar,
        FocusWardType.eveningAzkar,
      ]) {
        final localTracker = AzkarTrackerCubit();
        // Complete first 5 items and leave item 6 at 9/10 so 1 tap finishes the whole Misbaha list.
        for (int i = 0; i < 5; i++) {
          for (int c = 0; c < defaults[i].count; c++) {
            localTracker.incrementZikr(defaults[i]);
          }
        }
        for (int c = 0; c < defaults[5].count - 1; c++) {
          localTracker.incrementZikr(defaults[5]);
        }

        await coordinator.startSession(
          sessionId: 'active_${ward.name}',
          wardType: ward,
          quranGoal: ward == FocusWardType.quranReading
              ? QuranReadingGoal.pageCount(2)
              : null,
        );

        await tester.pumpWidget(
          MultiBlocProvider(
            key: ValueKey(ward),
            providers: [
              BlocProvider<AzkarTrackerCubit>.value(value: localTracker),
              BlocProvider<GamificationCubit>.value(value: gamificationCubit),
            ],
            child: MaterialApp(
              key: ValueKey('app_${ward.name}'),
              home: const MisbahaScreen(),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('إضغط للتسبيح'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        expect(find.byType(CelebrationDialog), findsOneWidget);
        expect(
          coordinator.state.status,
          FocusSessionStatus.active,
          reason: 'Finishing standalone Misbaha must not complete ${ward.name}',
        );
        expect(enforcementPort.stopCalls, 0);

        // Reset session before next ward loop iteration
        await coordinator.cancelSession();
        enforcementPort.stopCalls = 0;
        enforcementPort.isStopped = false;
        await localTracker.close();
      }
    });

    testWidgets('Finishing Morning Azkar inside MisbahaScreen does NOT cancel active Quran focus session', (tester) async {
      const morningItem = AzkarItem(
        category: 'أذكار الصباح',
        text: 'أصبحنا وأصبح الملك لله',
        description: '',
        reference: '',
        count: 1,
      );

      await coordinator.startSession(
        sessionId: 'active_quran_while_misbaha_azkar',
        wardType: FocusWardType.quranReading,
        quranGoal: QuranReadingGoal.pageCount(2),
      );

      await tester.pumpWidget(
        wrapWithProviders(
          const MisbahaScreen(dynamicAzkarList: [morningItem]),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('إضغط للتسبيح'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(CelebrationDialog), findsOneWidget);
      expect(coordinator.state.status, FocusSessionStatus.active);
      expect(coordinator.state.wardType, FocusWardType.quranReading);
      expect(enforcementPort.stopCalls, 0);
    });
  });
}
