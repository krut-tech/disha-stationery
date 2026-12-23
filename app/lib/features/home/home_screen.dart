import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/offline.dart';
import '../../data/repo.dart';
import '../billing/billing_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../more/more_screen.dart';
import '../offline/pending_screen.dart';
import '../orders/orders_screen.dart';
import '../stock/stock_screen.dart';
import 'settings_screen.dart';

/// App shell: phone = bottom tabs, tablet = icon rail, laptop = full side menu.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.pinOn, required this.onLockNow, required this.onPinChanged});
  final bool pinOn;
  final VoidCallback onLockNow;
  final VoidCallback onPinChanged;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  int _dashVer = 0;
  // A tab loads its data only when it is opened the first time (faster start).
  final Set<int> _seen = {0};
  Map<String, dynamic>? _profile;
  bool _loading = true;
  String? _err;
  Timer? _syncTimer;

  static const _dests = [
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.receipt_long_outlined, Icons.receipt_long, 'Billing'),
    (Icons.inventory_2_outlined, Icons.inventory_2, 'Stock'),
    (Icons.shopping_cart_outlined, Icons.shopping_cart, 'Orders'),
    (Icons.grid_view_outlined, Icons.grid_view, 'More'),
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
    OfflineQueue.init().then((_) => _sync());
    // Bills saved without internet are sent as soon as the server can be reached.
    _syncTimer = Timer.periodic(const Duration(seconds: 30), (_) => _sync());
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  Future<void> _sync() async {
    if (OfflineQueue.count.value == 0) return;
    final r = await SyncService.run();
    if (!mounted) return;
    if (r.done > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r.done} offline bill ban gaye')));
    }
    if (r.failed > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r.failed} offline bill me dikkat hai. Banner par tap karke dekho.')));
    }
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final p = await Repo.myProfile();
      if (!mounted) return;
      setState(() {
        _profile = p;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = errText(e);
        _loading = false;
      });
    }
  }

  Future<void> _claim() async {
    try {
      await Repo.claimOwner(null);
      await _loadProfile();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Nahi hua: ${errText(e)}')));
    }
  }

  // Visiting Home again reloads the dashboard numbers (new key = fresh load).
  void _goTab(int i) => setState(() {
        if (i == 0 && _tab != 0) _dashVer++;
        _seen.add(i);
        _tab = i;
      });

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(onPinChanged: widget.onPinChanged)));
  }

  Widget _pages() {
    final builders = <Widget Function()>[
      () => DashboardScreen(key: ValueKey(_dashVer), onGoTab: _goTab),
      () => const BillingScreen(),
      () => const StockScreen(),
      () => const OrdersScreen(),
      () => MoreScreen(onGoTab: _goTab, onPinChanged: widget.onPinChanged),
    ];
    return IndexedStack(index: _tab, children: [
      for (var i = 0; i < builders.length; i++) _seen.contains(i) ? builders[i]() : const SizedBox.shrink(),
    ]);
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Profile load nahi hua:\n$_err', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadProfile, child: const Text('Dobara try karo')),
          ]),
        ),
      );
    }
    if (_profile == null) return _OwnerSetup(onClaim: _claim);
    return LayoutBuilder(builder: (ctx, c) {
      final wide = c.maxWidth >= 700;
      final content = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 960), child: _pages()),
      );
      if (!wide) return content;
      final full = c.maxWidth >= 1100;
      return Row(children: [
        NavigationRail(
          selectedIndex: _tab,
          onDestinationSelected: _goTab,
          extended: full,
          labelType: full ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          destinations: [
            for (final d in _dests)
              NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: content),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.of(context).size.width < 700;
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          DishaLogo(size: 34),
          SizedBox(width: 10),
          Text('Disha Stationery', style: TextStyle(color: kBlue, fontWeight: FontWeight.w800)),
        ]),
        actions: [
          if (widget.pinOn) IconButton(tooltip: 'Lock', icon: const Icon(Icons.lock_outline), onPressed: widget.onLockNow),
          IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: _openSettings),
        ],
      ),
      body: Column(children: [
        const OfflineBanner(),
        Expanded(child: _body()),
      ]),
      bottomNavigationBar: (phone && _profile != null)
          ? NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _goTab,
              destinations: [
                for (final d in _dests)
                  NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
              ],
            )
          : null,
    );
  }
}

class _OwnerSetup extends StatelessWidget {
  const _OwnerSetup({required this.onClaim});
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Pehla owner setup', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text(
                'Ye account is shop ka owner banega. Ye sirf ek baar hota hai. Owner baad me staff add kar sakta hai.',
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onClaim, child: const Text('Mujhe owner banao')),
            ]),
          ),
        ),
      ),
    );
  }
}
