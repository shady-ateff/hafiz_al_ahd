import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:hafiz_al_ahd/features/focus_mode/presentation/services/focus_deep_link_manager.dart';

/// Shown exactly once per cold-start process lifetime.
/// Navigates [onDone] after the Lottie animation completes naturally.
class SplashScreen extends StatefulWidget {
  final Widget nextScreen;
  const SplashScreen({super.key, required this.nextScreen});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _didCompleteNavigation = false;

  @override
  void initState() {
    super.initState();
    FocusDeepLinkManager.markSplashActive();
    _controller = AnimationController(vsync: this);
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _navigate();
    }
  }

  void _navigate() {
    if (!mounted || _didCompleteNavigation) return;
    _didCompleteNavigation = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => widget.nextScreen,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation,
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusDeepLinkManager.markHomeReady();
    });
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    if (!_didCompleteNavigation) {
      FocusDeepLinkManager.clearSplashStateIfDisposedEarly();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Center(
        child: Lottie.asset(
          'assets/lotties/hafez_alahd_splash_v3.json',
          controller: _controller,
          onLoaded: (composition) {
            _controller
              ..duration = composition.duration
              ..forward();
          },
          fit: BoxFit.contain,
          frameRate: FrameRate.max,
        ),
      ),
    );
  }
}

