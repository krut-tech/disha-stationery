import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/pin_store.dart';
import 'data/repo.dart';
import 'features/auth/email_login_screen.dart';
import 'features/auth/pin_screens.dart';
import 'features/auth/splash_screen.dart';
import 'features/home/home_screen.dart';

/// Decides which screen to show: splash, email login, PIN set, PIN lock or home.
class AppGate extends StatefulWidget {
  const AppGate({super.key});
  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> with WidgetsBindingObserver {
  final _auth = Supabase.instance.client.auth;
  StreamSubscription<AuthState>? _sub;
  bool _ready = false;
  bool _pinOn = false;
  bool _locked = false;
  bool _offerPin = false;
  bool _hadSession = false;
  DateTime? _pausedAt;
  static const _relockAfter = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _boot() async {
    final pinOn = await PinStore.isEnabled();
    if (!mounted) return;
    _pinOn = pinOn;
    _hadSession = _auth.currentSession != null;
    _locked = _pinOn && _hadSession;
    _sub = _auth.onAuthStateChange.listen(_onAuth);
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _onAuth(AuthState s) async {
    if (!mounted || !_ready) return;
    final has = s.session != null;
    if (has && !_hadSession && !_pinOn) {
      _offerPin = true;
    }
    if (!has) {
      Repo.clearCatalog();
      await PinStore.clearAll();
      _pinOn = false;
      _locked = false;
      _offerPin = false;
    }
    _hadSession = has;
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final p = _pausedAt;
      if (_pinOn && _auth.currentSession != null && p != null && DateTime.now().difference(p) > _relockAfter) {
        setState(() => _locked = true);
      }
    }
  }

  Future<void> _refreshPin() async {
    final on = await PinStore.isEnabled();
    if (!mounted) return;
    setState(() => _pinOn = on);
  }

  Future<void> _logout() async {
    await PinStore.clearAll();
    await _auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SplashScreen();
    if (_auth.currentSession == null) return const EmailLoginScreen();
    if (_offerPin) {
      return PinSetScreen(
        onDone: () => setState(() {
          _offerPin = false;
          _pinOn = true;
        }),
        onSkip: () => setState(() => _offerPin = false),
      );
    }
    if (_locked) {
      return PinLockScreen(
        onUnlocked: () => setState(() => _locked = false),
        onForgot: _logout,
      );
    }
    return HomeScreen(
      pinOn: _pinOn,
      onLockNow: () => setState(() => _locked = true),
      onPinChanged: _refreshPin,
    );
  }
}
