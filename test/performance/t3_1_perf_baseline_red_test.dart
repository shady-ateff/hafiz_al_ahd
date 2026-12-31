import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/core/theme/cubit/theme_cubit.dart';
import 'package:hafiz_al_ahd/core/widgets/gradient_text.dart';
import 'package:hafiz_al_ahd/features/home/domain/entities/prayer_times_entity.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/time_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/prayer_alert_quick_toggle.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/prayer_card_widget.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/prayer_times_grid.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/time_date_section.dart';
import 'package:hafiz_al_ahd/features/notifications/developer/presentation/widgets/catalog_draft_entry_dialog.dart';
import 'package:hafiz_al_ahd/features/notifications/presentation/cubit/prayer_alarm_settings_cubit.dart';
import 'package:hafiz_al_ahd/features/notifications/presentation/cubit/prayer_alarm_settings_state.dart';
import 'package:hafiz_al_ahd/features/quran_audio/core/audio/quran_audio_player.dart';
import 'package:hafiz_al_ahd/features/quran_audio/presentation/cubit/quran_audio_cubit.dart';
import 'package:hafiz_al_ahd/features/quran_audio/presentation/cubit/quran_audio_state.dart';
import 'package:hafiz_al_ahd/features/quran_audio/presentation/widgets/quran_audio_dynamic_island.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestTimeCubit extends Cubit<DateTime> implements TimeCubit {
  _TestTimeCubit(super.initialState);

  @override
  void Function(DateTime newTime)? get onDayChanged => null;

  void emitTime(DateTime time) => emit(time);
}

class _TestPrayerTimesCubit extends Cubit<PrayerTimesStates>
    implements PrayerTimesCubit {
  _TestPrayerTimesCubit(super.initialState);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPrayerAlarmSettingsCubit extends Cubit<PrayerAlarmSettingsState>
    implements PrayerAlarmSettingsCubit {
  _StubPrayerAlarmSettingsCubit() : super(const PrayerAlarmSettingsState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubQuranAudioCubit extends Cubit<QuranAudioState>
    implements QuranAudioCubit {
  _StubQuranAudioCubit(super.initialState);

  void emitState(QuranAudioState nextState) => emit(nextState);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PrayerTimesEntity _samplePrayerTimes(DateTime baseDay) {
  return PrayerTimesEntity(
    fajr: DateTime(baseDay.year, baseDay.month, baseDay.day, 5, 0),
    sunrise: DateTime(baseDay.year, baseDay.month, baseDay.day, 6, 20),
    dhuhr: DateTime(baseDay.year, baseDay.month, baseDay.day, 12, 0),
    asr: DateTime(baseDay.year, baseDay.month, baseDay.day, 15, 15),
    maghrib: DateTime(baseDay.year, baseDay.month, baseDay.day, 17, 45),
    isha: DateTime(baseDay.year, baseDay.month, baseDay.day, 19, 5),
    tomorrowFajr: DateTime(baseDay.year, baseDay.month, baseDay.day + 1, 5, 1),
  );
}

Widget _wrapHomeProviders({
  required Widget child,
  required _TestTimeCubit timeCubit,
  PrayerTimesEntity? entity,
}) {
  final day = timeCubit.state;
  return MultiBlocProvider(
    providers: [
      BlocProvider<TimeCubit>.value(value: timeCubit),
      BlocProvider<ThemeCubit>(create: (_) => ThemeCubit()),
      BlocProvider<PrayerTimesCubit>.value(
        value: _TestPrayerTimesCubit(
          PrayerTimesLoaded(entity ?? _samplePrayerTimes(day), city: 'الرياض'),
        ),
      ),
      BlocProvider<PrayerAlarmSettingsCubit>.value(
        value: _StubPrayerAlarmSettingsCubit(),
      ),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('ar', null);
    SharedPreferences.setMockInitialValues({
      'iqama_fajr': 25,
      'iqama_dhuhr': 15,
      'iqama_asr': 15,
      'iqama_maghrib': 10,
      'iqama_isha': 15,
    });
    final prefs = await SharedPreferences.getInstance();
    if (!sl.isRegistered<SharedPreferences>()) {
      sl.registerSingleton<SharedPreferences>(prefs);
    }
  });

  group('T3.1 RED — Performance Baseline & Targets', () {
    testWidgets(
      '1. PrayerTimesGrid: 5 TimeCubit ticks must NOT rebuild non-countdown card UI and must isolate repaints with RepaintBoundary',
      (WidgetTester tester) async {
        final t0 = DateTime(2026, 12, 31, 11, 0, 0);
        final timeCubit = _TestTimeCubit(t0);

        await tester.pumpWidget(
          _wrapHomeProviders(
            timeCubit: timeCubit,
            child: const SizedBox(
              width: 400,
              height: 600,
              child: PrayerTimesGrid(crossAxisCount: 2, isActive: true),
            ),
          ),
        );
        // Let FutureBuilder resolve iqama delays
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final int customRepaintBoundaries = find
            .descendant(
              of: find.byType(PrayerTimesGrid),
              matching: find.byType(RepaintBoundary),
            )
            .evaluate()
            .length;

        int quickToggleRebuilds = 0;
        int prayerCardRebuilds = 0;
        int nextPrayerTimerRebuilds = 0;
        int animatedContainerRebuilds = 0;

        final prevCallback = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
          prevCallback?.call(element, builtOnce);
          final runtime = element.widget.runtimeType;
          if (runtime == PrayerAlertQuickToggle) {
            quickToggleRebuilds++;
          } else if (runtime == PrayerCard) {
            prayerCardRebuilds++;
          } else if (runtime == NextPrayerTimer) {
            nextPrayerTimerRebuilds++;
          } else if (runtime == AnimatedContainer) {
            animatedContainerRebuilds++;
          }
        };

        try {
          for (int sec = 1; sec <= 5; sec++) {
            timeCubit.emitTime(t0.add(Duration(seconds: sec)));
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevCallback;
        }

        debugPrint(
          '[T3.1 BASELINE #1 PrayerTimesGrid / 5 ticks] '
          'quickToggleRebuilds=$quickToggleRebuilds, '
          'animatedContainerRebuilds=$animatedContainerRebuilds, '
          'prayerCardRebuilds=$prayerCardRebuilds, '
          'nextPrayerTimerRebuilds=$nextPrayerTimerRebuilds, '
          'repaintBoundariesInGrid=$customRepaintBoundaries',
        );

        expect(
          quickToggleRebuilds,
          0,
          reason:
              'Non-countdown PrayerAlertQuickToggle across 6 cards rebuilt $quickToggleRebuilds times over 5 TimeCubit ticks',
        );
        expect(
          customRepaintBoundaries,
          greaterThanOrEqualTo(1),
          reason:
              'PrayerTimesGrid / PrayerCard / NextPrayerTimer has $customRepaintBoundaries RepaintBoundary nodes',
        );
      },
    );

    testWidgets(
      '2. TimeDateSection: 5 same-minute TimeCubit ticks must NOT rebuild day-name GradientText and must isolate repaints',
      (WidgetTester tester) async {
        final t0 = DateTime(2026, 12, 31, 12, 0, 0);
        final timeCubit = _TestTimeCubit(t0);

        await tester.pumpWidget(
          _wrapHomeProviders(
            timeCubit: timeCubit,
            child: const SizedBox(
              width: 400,
              height: 300,
              child: TimeDateSection(
                isLandscape: false,
                isMobile: true,
                isActive: true,
              ),
            ),
          ),
        );
        await tester.pump();

        final int repaintBoundaryCount = find
            .descendant(
              of: find.byType(TimeDateSection),
              matching: find.byType(RepaintBoundary),
            )
            .evaluate()
            .length;

        int gradientTextRebuilds = 0;
        int clockSectionRebuilds = 0;
        final prevCallback = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
          prevCallback?.call(element, builtOnce);
          final runtime = element.widget.runtimeType;
          if (runtime == GradientText) {
            gradientTextRebuilds++;
          } else if (runtime == ClockSectionBuilder) {
            clockSectionRebuilds++;
          }
        };

        try {
          for (int sec = 1; sec <= 5; sec++) {
            timeCubit.emitTime(t0.add(Duration(seconds: sec)));
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevCallback;
        }

        debugPrint(
          '[T3.1 BASELINE #2 TimeDateSection / 5 same-minute ticks] '
          'gradientTextRebuilds=$gradientTextRebuilds, '
          'clockSectionRebuilds=$clockSectionRebuilds, '
          'repaintBoundaries=$repaintBoundaryCount',
        );

        expect(
          gradientTextRebuilds,
          0,
          reason:
              'Day-name GradientText & Hijri/date section rebuilt $gradientTextRebuilds times on same-minute second ticks',
        );
        expect(
          repaintBoundaryCount,
          greaterThanOrEqualTo(1),
          reason: 'TimeDateSection should wrap ticking UI in RepaintBoundary',
        );
      },
    );

    testWidgets(
      '3. PrayerTimesGrid.build() must NOT allocate a fresh GetIqamaDelaysUseCase Future on parent rebuilds',
      (WidgetTester tester) async {
        final t0 = DateTime(2026, 12, 31, 11, 0, 0);
        final timeCubit = _TestTimeCubit(t0);
        late void Function(VoidCallback) triggerParentRebuild;
        int tick = 0;

        await tester.pumpWidget(
          _wrapHomeProviders(
            timeCubit: timeCubit,
            child: StatefulBuilder(
              builder: (context, setState) {
                triggerParentRebuild = setState;
                return SizedBox(
                  width: 400,
                  height: 600,
                  key: ValueKey('parent_wrap_$tick'),
                  child: const PrayerTimesGrid(
                    crossAxisCount: 2,
                    isActive: true,
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final seenFutures = <Future<Map<String, int>>>{};
        void collectFuture() {
          final fbFinder = find.descendant(
            of: find.byType(PrayerTimesGrid),
            matching: find.byWidgetPredicate(
              (w) => w is FutureBuilder<Map<String, int>>,
            ),
          );
          for (final element in fbFinder.evaluate()) {
            final fb = element.widget as FutureBuilder<Map<String, int>>;
            if (fb.future != null) {
              seenFutures.add(fb.future!);
            }
          }
        }

        collectFuture();
        for (int i = 1; i <= 5; i++) {
          triggerParentRebuild(() {
            tick = i;
          });
          await tester.pump();
          collectFuture();
        }

        debugPrint(
          '[T3.1 BASELINE #3 GetIqamaDelaysUseCase inside build()] '
          'distinctFutureCount=${seenFutures.length} across 6 builds',
        );

        expect(
          seenFutures.length,
          lessThanOrEqualTo(1),
          reason:
              'PrayerTimesGrid.build() created ${seenFutures.length} distinct GetIqamaDelaysUseCase Futures across 6 builds',
        );
      },
    );

    testWidgets(
      '4. PrayerCard must NOT animate BoxShadow blurRadius on every display frame',
      (WidgetTester tester) async {
        final now = DateTime(2026, 12, 31, 10, 0, 0);
        final nextTime = DateTime(2026, 12, 31, 12, 0, 0); // > 30m away
        final timeCubit = _TestTimeCubit(now);

        await tester.pumpWidget(
          _wrapHomeProviders(
            timeCubit: timeCubit,
            child: SizedBox(
              width: 220,
              height: 180,
              child: PrayerCard(
                name: 'الظهر',
                displayTime: nextTime,
                time: nextTime,
                remaining: null,
                icon: Icons.wb_sunny,
                isWideLayout: false,
                isNextPrayer: true,
                isActive: true,
              ),
            ),
          ),
        );
        await tester.pump();

        double? readCardShadowBlur() {
          final finder = find.descendant(
            of: find.byType(PrayerCard),
            matching: find.byType(AnimatedContainer),
          );
          final animatedContainer =
              tester.widgetList<AnimatedContainer>(finder).first;
          final decoration = animatedContainer.decoration as BoxDecoration?;
          final shadows = decoration?.boxShadow;
          if (shadows == null || shadows.isEmpty) return 0.0;
          return shadows.first.blurRadius;
        }

        final blurAtT0 = readCardShadowBlur();
        await tester.pump(const Duration(milliseconds: 500));
        final blurAtT500 = readCardShadowBlur();

        debugPrint(
          '[T3.1 BASELINE #4 PrayerCard BoxShadow] '
          'blurAtT0=$blurAtT0, blurAtT500=$blurAtT500, '
          'animatingPerFrame=${blurAtT0 != blurAtT500}',
        );

        expect(
          blurAtT0 == blurAtT500,
          isTrue,
          reason:
              'PrayerCard BoxShadow.blurRadius is animating per frame ($blurAtT0 -> $blurAtT500)',
        );
      },
    );

    testWidgets(
      '5. QuranAudioDynamicIsland _waveController must NOT keep ticking when idle, paused, or hidden',
      (WidgetTester tester) async {
        final audioCubit = _StubQuranAudioCubit(
          const QuranAudioState(playbackStatus: QuranPlaybackStatus.idle),
        );
        bool isFullScreen = false;

        Widget buildIsland() {
          return BlocProvider<QuranAudioCubit>.value(
            value: audioCubit,
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, _) {
                    return QuranAudioDynamicIsland(
                      isFullScreen: isFullScreen,
                    );
                  },
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildIsland());
        for (int i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final idleTickers = SchedulerBinding.instance.transientCallbackCount;

        audioCubit.emitState(
          const QuranAudioState(playbackStatus: QuranPlaybackStatus.paused),
        );
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final pausedTickers = SchedulerBinding.instance.transientCallbackCount;

        audioCubit.emitState(
          const QuranAudioState(playbackStatus: QuranPlaybackStatus.playing),
        );
        await tester.pump(const Duration(milliseconds: 50));
        isFullScreen = true;
        await tester.pumpWidget(buildIsland());
        for (int i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final fullScreenTickers =
            SchedulerBinding.instance.transientCallbackCount;

        debugPrint(
          '[T3.1 BASELINE #5 QuranAudioDynamicIsland _waveController] '
          'idleTickers=$idleTickers, '
          'pausedTickers=$pausedTickers, '
          'fullScreenHiddenTickers=$fullScreenTickers',
        );

        expect(
          idleTickers,
          0,
          reason:
              'Expected 0 active animation tickers while audio is idle, got $idleTickers',
        );
        expect(
          pausedTickers,
          0,
          reason:
              'Expected 0 active animation tickers while audio is paused, got $pausedTickers',
        );
        expect(
          fullScreenTickers,
          0,
          reason:
              'Expected 0 active animation tickers while Dynamic Island is hidden in fullScreen mode, got $fullScreenTickers',
        );
      },
    );

    testWidgets(
      '6. Dialog TextEditingController in CatalogDraftEntryDialog._importFromLocalFile must be disposed when dialog closes',
      (WidgetTester tester) async {
        final createdControllers = <Object>{};
        final disposedControllers = <Object>{};

        void memoryListener(ObjectEvent event) {
          if (event.object is TextEditingController) {
            if (event is ObjectCreated) {
              createdControllers.add(event.object);
            } else if (event is ObjectDisposed) {
              disposedControllers.add(event.object);
            }
          }
        }

        FlutterMemoryAllocations.instance.addListener(memoryListener);
        try {
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(
                body: CatalogDraftEntryDialog(),
              ),
            ),
          );
          await tester.pump();

          final int baselineCount = createdControllers.length;
          // Open local file import sub-dialog (creates pathController)
          await tester.tap(find.text('استيراد وحساب البصمة من ملف محلي'));
          await tester.pumpAndSettle();

          // Dismiss sub-dialog via cancel
          await tester.tap(find.text('إلغاء').last);
          await tester.pumpAndSettle();

          final leakedDialogControllers = createdControllers
              .skip(baselineCount)
              .where((obj) => !disposedControllers.contains(obj))
              .toList();

          debugPrint(
            '[T3.1 BASELINE #6 Undisposed TextEditingController] '
            'dialogCreated=${createdControllers.length - baselineCount}, '
            'leakedCount=${leakedDialogControllers.length}',
          );

          expect(
            leakedDialogControllers,
            isEmpty,
            reason:
                'Local TextEditingController in _importFromLocalFile was not disposed after dialog closed (leaked=${leakedDialogControllers.length})',
          );
        } finally {
          FlutterMemoryAllocations.instance.removeListener(memoryListener);
        }
      },
    );
  });
}
