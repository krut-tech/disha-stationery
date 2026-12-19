import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One foreground poll per signed-in shell. Only a change token crosses the wire.
class ShopSync {
  static final online=ValueNotifier<bool?>(null);
  static final version = ValueNotifier<int>(0);
  static Timer? _debounce;
  static void changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => version.value++);
  }

  String? _last;
  bool _checking = false;
  bool _offline = false;
  DateTime _checked = DateTime.now();

  Future<void> check() async {
    if (_checking || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _checking = true;
    try {
      final token = await Supabase.instance.client.rpc('shop_revision')
          .timeout(const Duration(seconds: 10));
      final now = DateTime.now();
      if (token != _last || _offline || now.difference(_checked).inMinutes >= 5) {
        _last = token as String?;
        _checked = now;
        changed();
      }
      online.value=token!=null;
      _offline = false;
    } catch (_) {
      online.value=false;
      _offline = true;
    } finally {
      _checking = false;
    }
  }
}

/// Hidden routes and inactive tabs wait until visible. Never recreate a cart or form.
mixin ShopWatch<T extends StatefulWidget> on State<T> {
  void refreshShop();
  bool _active = false;
  bool _dirty = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ShopSync.version.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    if (_active && _dirty) _changed();
  }

  void _changed() {
    _dirty = true;
    if (!_active || _timer != null) return;
    _timer = Timer(Duration.zero, () {
      _timer = null;
      if (mounted && _active) {
        _dirty = false;
        refreshShop();
      }
    });
  }

  @override
  void dispose() {
    ShopSync.version.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }
}
