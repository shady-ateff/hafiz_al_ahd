import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/app/app_navigator.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/core/errors/failure.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/cubit/azkar_tracker_cubit.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/screens/azkar_list_screen.dart';
import 'package:hafiz_al_ahd/features/azkar/presentation/screens/misbaha_screen.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/datasources/focus_session_local_data_source.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/ports/in_memory_adhkar_completion_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/ports/in_memory_quran_reading_completion_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/data/repositories/focus_session_repository_impl.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_enforcement_status.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/focus_ward_type.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/entities/quran_reading_goal.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/ports/focus_enforcement_port.dart';
import 'package:hafiz_al_ahd/features/focus_mode/domain/services/focus_session_coordinator.dart';
import 'package:hafiz_al_ahd/features/focus_mode/presentation/services/focus_deep_link_manager.dart';
import 'package:hafiz_al_ahd/features/gamification/data/models/badge_model.dart';
import 'package:hafiz_al_ahd/features/gamification/data/models/user_profile_model.dart';
import 'package:hafiz_al_ahd/features/gamification/domain/repositories/gamification_repository.dart';
import 'package:hafiz_al_ahd/features/gamification/presentation/cubit/gamification_cubit.dart';
import 'package:hafiz_al_ahd/features/quran/domain/entities/quran_page.dart';
import 'package:hafiz_al_ahd/features/quran/domain/repositories/base_quran_repository.dart';
import 'package:hafiz_al_ahd/features/quran/domain/usecases/get_quran_page_use_case.dart';
import 'package:hafiz_al_ahd/features/quran/presentation/cubit/quran_cubit.dart';
import 'package:hafiz_al_ahd/features/quran/presentation/cubit/quran_settings_cubit.dart';
import 'package:hafiz_al_ahd/features/quran/presentation/cubit/quran_state.dart';
import 'package:hafiz_al_ahd/features/quran/presentation/screens/quran_screen.dart';
import 'package:hafiz_al_ahd/features/splash/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubEnforcementPort implements FocusEnforcementPort {
  @override
  Future<bool> startEnforcement({
    required String sessionId,
    required String wardTitle,
  }) async =>
      true;

  @override
  Future<bool> stopEnforcement() async => true;

  @override
  Future<bool> isEnforcing() async => true;

  @override
  Future<FocusEnforcementStatus> getEnforcementStatus() async =>
      FocusEnforcementStatus.stopped();
}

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

class _FakeQuranRepository implements BaseQuranRepository {
  @override
  Future<Either<Failure, QuranPage>> getQuranPage(int pageNumber) async {
    return Right(
      QuranPage(
        pageNumber: pageNumber,
        lines: const [
          QuranLine(
            lineNumber: 1,
            surahNumber: 1,
            text: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
          ),
        ],
      ),
    );
  }
}

class _StubQuranCubit extends QuranCubit {
  final Map<int, QuranState> _cache = {};

  _StubQuranCubit()
      : super(
          getQuranPageUseCase: GetQuranPageUseCase(_FakeQuranRepository()),
        );

  @override
  Future<void> initFonts() async {}

  @override
  QuranPageLoaded? getCachedPage(int pageNumber) =>
      _cache[pageNumber] as QuranPageLoaded?;

  @override
  Future<void> loadPage(int pageNumber) async {
    final loaded = _cache[pageNumber] as QuranPageLoaded? ??
        QuranPageLoaded(
          page: QuranPage(
            pageNumber: pageNumber,
            lines: const [
              QuranLine(
                lineNumber: 1,
                surahNumber: 1,
                text: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
              ),
            ],
          ),
          isFontLoaded: true,
        );
    _cache[pageNumber] = loaded;
    if (!isClosed) emit(loaded);
  }

  @override
  Future<void> preloadPage(int pageNumber) async {
    _cache[pageNumber] = QuranPageLoaded(
      page: QuranPage(
        pageNumber: pageNumber,
        lines: const [
          QuranLine(
            lineNumber: 1,
            surahNumber: 1,
            text: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
          ),
        ],
      ),
      isFontLoaded: true,
    );
  }
}

class _FakeHomeScreen extends StatelessWidget {
  const _FakeHomeScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Home Placeholder')),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late InMemoryQuranReadingCompletionPort quranPort;
  late InMemoryAdhkarCompletionPort adhkarPort;
  late FocusSessionCoordinator coordinator;
  late _StubQuranCubit quranCubit;
  late QuranSettingsCubit quranSettingsCubit;
  late AzkarTrackerCubit azkarTrackerCubit;
  late GamificationCubit gamificationCubit;

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    FocusDeepLinkManager.resetForTest();
    await sl.reset();
    SharedPreferences.setMockInitialValues({
      'last_quran_page': 1,
      'quran_fonts_extracted': true,
      'quran_gesture_onboarding_shown': true,
      'focus_mode_master_enabled': true,
    });
    prefs = await SharedPreferences.getInstance();
    sl.registerSingleton<SharedPreferences>(prefs);

    quranPort = InMemoryQuranReadingCompletionPort();
    adhkarPort = InMemoryAdhkarCompletionPort();
    coordinator = FocusSessionCoordinator(
      adhkarPort: adhkarPort,
      quranPort: quranPort,
      enforcementPort: _StubEnforcementPort(),
      repository: FocusSessionRepositoryImpl(
        localDataSource: FocusSessionLocalDataSourceImpl.inMemory(),
      ),
    );
    sl.registerSingleton<FocusSessionCoordinator>(coordinator);

    quranCubit = _StubQuranCubit();
    quranSettingsCubit = QuranSettingsCubit(sharedPreferences: prefs);
    azkarTrackerCubit = AzkarTrackerCubit();
    gamificationCubit = GamificationCubit(
      repository: _FakeGamificationRepository(),
    );
    await gamificationCubit.init();
  });

  tearDown(() async {
    FocusDeepLinkManager.resetForTest();
    await quranCubit.close();
    await quranSettingsCubit.close();
    await azkarTrackerCubit.close();
    await gamificationCubit.close();
    coordinator.dispose();
    quranPort.dispose();
    adhkarPort.dispose();
    await sl.reset();
  });

  Widget buildTestApp({required Widget home}) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<QuranCubit>.value(value: quranCubit),
        BlocProvider<QuranSettingsCubit>.value(value: quranSettingsCubit),
        BlocProvider<AzkarTrackerCubit>.value(value: azkarTrackerCubit),
        BlocProvider<GamificationCubit>.value(value: gamificationCubit),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        home: home,
      ),
    );
  }

  group('T2.0B RED — Deep Link Routing & Cold-Start SplashScreen Race', () {
    testWidgets(
      'routesQuranReadingWardToQuranScreenNotMisbaha',
      (tester) async {
        await coordinator.startSession(
          sessionId: 'sched_quran_kahf',
          wardType: FocusWardType.quranReading,
          quranGoal: QuranReadingGoal.pageCount(2),
        );

        await tester.pumpWidget(buildTestApp(home: const _FakeHomeScreen()));
        await tester.pump();

        // Trigger deep link for an active FocusWardType.quranReading session
        // whose ward title (e.g. "سورة الكهف") does not contain literal "قرآن".
        unawaited(FocusDeepLinkManager.navigateToWard('سورة الكهف'));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          find.byType(QuranScreen),
          findsOneWidget,
          reason:
              'FocusWardType.quranReading deep link must open QuranScreen rather than MisbahaScreen.',
        );
        expect(find.byType(MisbahaScreen), findsNothing);

        // Clean up pushed route + cooldown timer before test ends
        navigatorKey.currentState?.popUntil((r) => r.isFirst);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1100));
      },
    );

    testWidgets(
      'routesMorningAndEveningAzkarWardsToAzkarListScreen',
      (tester) async {
        await tester.pumpWidget(buildTestApp(home: const _FakeHomeScreen()));
        await tester.pump();

        // 1. Morning Azkar -> must open AzkarListScreen (not MisbahaScreen)
        await tester.runAsync(
          () => FocusDeepLinkManager.navigateToWard(
            FocusWardType.morningAzkar.displayName,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          find.byType(AzkarListScreen),
          findsOneWidget,
          reason:
              'Morning Azkar deep link must open AzkarListScreen (not MisbahaScreen).',
        );
        expect(find.byType(MisbahaScreen), findsNothing);

        final morningScreen =
            tester.widget<AzkarListScreen>(find.byType(AzkarListScreen));
        expect(morningScreen.categoryTitle, 'أذكار الصباح');
        expect(morningScreen.azkarList, isNotEmpty);

        // Pop Morning Azkar screen and clear navigation cooldown
        navigatorKey.currentState?.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1100));

        // 2. Evening Azkar -> must open AzkarListScreen (not MisbahaScreen)
        await tester.runAsync(
          () => FocusDeepLinkManager.navigateToWard(
            FocusWardType.eveningAzkar.displayName,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          find.byType(AzkarListScreen),
          findsOneWidget,
          reason:
              'Evening Azkar deep link must open AzkarListScreen (not MisbahaScreen).',
        );
        expect(find.byType(MisbahaScreen), findsNothing);

        final eveningScreen =
            tester.widget<AzkarListScreen>(find.byType(AzkarListScreen));
        expect(eveningScreen.categoryTitle, 'أذكار المساء');
        expect(eveningScreen.azkarList, isNotEmpty);

        navigatorKey.currentState?.popUntil((r) => r.isFirst);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1100));
      },
    );

    testWidgets(
      'coldStartDeepLinkQueuedDuringSplashAndNavigatedAfterHomeMounts',
      (tester) async {
        await tester.pumpWidget(
          buildTestApp(
            home: const SplashScreen(nextScreen: _FakeHomeScreen()),
          ),
        );
        await tester.pump();

        // Allow Lottie asset bundle decode + composition load while SplashScreen stays mounted
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pump();

        expect(find.byType(SplashScreen), findsOneWidget);
        expect(find.byType(_FakeHomeScreen), findsNothing);

        // Simulate deep link arriving twice during SplashScreen (e.g. getPendingWardIntent + onNavigateToWard)
        unawaited(
          FocusDeepLinkManager.navigateToWard(
            FocusWardType.quranReading.displayName,
          ),
        );
        await tester.pump(const Duration(milliseconds: 1100));
        unawaited(
          FocusDeepLinkManager.navigateToWard(
            FocusWardType.quranReading.displayName,
          ),
        );
        await tester.pump();

        // Complete the ~8.67s Lottie splash animation + 400ms transition so SplashScreen replaces with Home
        await tester.pump(const Duration(seconds: 9));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));

        // Desired behavior:
        // 1. SplashScreen finished transitioning to Home.
        expect(find.byType(SplashScreen), findsNothing);

        // 2. Queued deep link pushed QuranScreen ON TOP OF Home (not wiped out by pushReplacement).
        expect(
          find.byType(QuranScreen),
          findsOneWidget,
          reason:
              'Deep link triggered during SplashScreen must be queued and pushed after Home mounts instead of being wiped by pushReplacement.',
        );

        // 3. Popping QuranScreen once returns directly to _FakeHomeScreen (did not push twice).
        navigatorKey.currentState?.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(QuranScreen), findsNothing);
        expect(find.byType(_FakeHomeScreen), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 1100));
      },
    );
  });
}
