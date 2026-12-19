import 'dart:async';
import '../auth/shop_security.dart';
import '../../data/bill_queue.dart';
import "package:supabase_flutter/supabase_flutter.dart" show Supabase;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/repo.dart';
import '../billing/billing_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../more/more_screen.dart';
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
  final _visited = <int>{0};
  Timer? _retry;

  bool _can(String feature) => _profile?['role'] == 'owner' ||
      ((_profile?['features'] as List?) ?? []).contains(feature);

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  Future<void> _sync() async {
    try {
      final result = await BillQueue.sync();
      if (mounted && result != null && result.contains('synced') && _tab == 0) {
        setState(() => _dashVer++);
      }
    } catch (_) {
      // A manual retry and storage errors are visible under More > Sync.
    }
  }
  int _dashVer = 0;
  Map<String, dynamic>? _profile;
  bool _loading = true;
  String? _err;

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
        _retry?.cancel();
        if (p != null && p['challenge'] == null) {
          _sync();
          _retry = Timer.periodic(const Duration(seconds: 30), (_) => _sync());
        }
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


  // Visiting Home again reloads the dashboard numbers (new key = fresh load).
  void _goTab(int i) => setState(() {
        if (i == 0 && _tab != 0) _dashVer++;
        _visited.add(i);
        _tab = i;
      });

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(onPinChanged: widget.onPinChanged)));
  }

  Widget _pages() {
    const requirements = ['', 'billing', 'stock', 'orders', ''];
    final pages = <Widget>[
      if (_tab == 0) DashboardScreen(key: ValueKey(_dashVer), onGoTab: _goTab) else const SizedBox.shrink(),
      const BillingScreen(),
      const StockScreen(),
      const OrdersScreen(),
      MoreScreen(onGoTab: _goTab, onPinChanged: widget.onPinChanged),
    ];
    return IndexedStack(index: _tab, children: [
      for (var i = 0; i < pages.length; i++)
        if (!_visited.contains(i)) const SizedBox.shrink()
        else if (requirements[i].isNotEmpty && !_can(requirements[i]))
          const Center(child: Text('Ask the owner for access to this feature.'))
        else ExcludeFocus(excluding: i != _tab, child: pages[i]),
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
    if (_profile?['challenge'] != null) {
      return ShopSecurity(factor: _profile!['challenge'], onVerified: _loadProfile);
    }
    if (_profile == null) return _AccessPending(onReload: _loadProfile);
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
    if (_profile?['challenge'] != null) return _body();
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
      body: _body(),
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

class _AccessPending extends StatelessWidget {
  const _AccessPending({required this.onReload});
  final VoidCallback onReload;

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
              const Text('Shop access pending', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text(
                'Shop owner se is account ka access maangiye. Access milne par dobara check karein.',
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onReload, child: const Text('Dobara check karo')),
              TextButton(onPressed: () => Supabase.instance.client.auth.signOut(), child: const Text("Sign out")),
            ]),
          ),
        ),
      ),
    );
  }
}
