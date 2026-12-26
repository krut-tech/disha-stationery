import 'data/push.dart';
import 'core/counter_preferences.dart';
import 'data/alerts.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
  Timer? _idle;
  void _arm(){
    _idle?.cancel();
    if(_pinOn && !_locked && _auth.currentSession!=null){
      _idle=Timer(counterPrefs.idle,_lock);
    }
  }
  void _pointer(PointerEvent e){if(e is PointerDownEvent || e is PointerSignalEvent)_arm();}
  bool _key(KeyEvent e){_arm();return false;}
  void _lock(){
    if(!mounted || !_pinOn || _locked || _auth.currentSession==null)return;
    FocusManager.instance.primaryFocus?.unfocus();
    // Clear both the current and queued counter messages before showing PIN.
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.clearSnackBars();
    messenger?.removeCurrentSnackBar();
    Navigator.of(context).popUntil((route)=>route.isFirst);
    setState(()=>_locked=true);
    _idle?.cancel();
  }
  bool _ready = false;
  bool _pinOn = false;
  bool _locked = false;
  bool _offerPin = false;
  bool _hadSession = false;
  DateTime? _pausedAt;
  Duration get _relockAfter => counterPrefs.background;

  @override
  void initState() {
    super.initState();
    counterPrefs.addListener(_arm);
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    _sub?.cancel();
    counterPrefs.removeListener(_arm);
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
      Navigator.of(context).popUntil((route)=>route.isFirst);
      ShopPush.signedOut();
      unawaited(ShopAlerts.clear());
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
      _pausedAt = null;
      if (_pinOn && _auth.currentSession != null && p != null && DateTime.now().difference(p) >= _relockAfter) {
        _lock();
      }
    }
  }

  Future<void> _refreshPin() async {
    final on = await PinStore.isEnabled();
    if (!mounted) return;
    setState(() => _pinOn = on);
    _arm();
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
          _arm();
        }),
        onSkip: () => setState(() => _offerPin = false),
      );
    }
    if (_locked) {
      return PinLockScreen(
        biometric:true,
        onUnlocked: () {if(mounted){setState(() => _locked = false);_arm();}},
        onForgot: _logout,
      );
    }
    return HomeScreen(
      pinOn: _pinOn,
      onLockNow: _lock,
      onPinChanged: _refreshPin,
    );
  }
}
