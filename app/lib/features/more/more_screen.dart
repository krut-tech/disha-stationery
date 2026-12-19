import 'package:flutter/material.dart';
import '../auth/shop_security.dart';
import 'sync_screen.dart';
import '../../core/theme.dart';
import '../billing/bills_screen.dart';
import '../expenses/expenses_screen.dart';
import '../home/settings_screen.dart';
import '../reports/reports_screen.dart';
import '../stock/categories_screen.dart';
import '../udhar/udhar_screen.dart';
import '../users/users_screen.dart';
import 'shop_profile_screen.dart';

class ComingSoon extends StatelessWidget {
  const ComingSoon({super.key, required this.title, required this.icon});
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: kBlue),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Ye screen agle step me aayegi', style: TextStyle(color: Color(0xFF6B7688))),
        ]),
      );
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, required this.onGoTab, required this.onPinChanged});
  final void Function(int tab) onGoTab;
  final VoidCallback onPinChanged;

  void _push(BuildContext c, Widget w) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => w));

  void _soon(BuildContext c) =>
      ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Ye feature agle step me aayega')));

  Widget _tile(BuildContext c, IconData icon, String label, VoidCallback? onTap) => SizedBox(
        width: 84,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap ?? () => _soon(c),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: onTap == null ? const Color(0xFFEEF1F6) : const Color(0xFFEAF0FB),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: onTap == null ? const Color(0xFF9AA5B8) : kBlue),
              ),
              const SizedBox(height: 6),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );

  Widget _group(String title, List<Widget> tiles) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
          child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF6B7688))),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: tiles),
      ]);

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Sab features', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      _group('SALE AUR UDHAR', [
        _tile(context, Icons.receipt_long, 'New Bill', () => onGoTab(1)),
        _tile(context, Icons.history, 'Bills', () => _push(context, const BillsScreen())),
        _tile(context, Icons.menu_book_outlined, 'Udhar khata', () => _push(context, const UdharScreen(dueOnly: false))),
        _tile(context, Icons.currency_rupee, 'Payment lo', () => _push(context, const UdharScreen())),
        _tile(context, Icons.point_of_sale, 'Counter order', null),
      ]),
      _group('STOCK AUR KHARIDI', [
        _tile(context, Icons.inventory_2_outlined, 'Stock', () => onGoTab(2)),
        _tile(context, Icons.sell_outlined, 'Category', () => _push(context, const CategoriesScreen())),
        _tile(context, Icons.local_shipping_outlined, 'Suppliers', null),
        _tile(context, Icons.document_scanner_outlined, 'Scan bill', null),
      ]),
      _group('REPORT AUR HISAB', [
        _tile(context, Icons.bar_chart, 'Reports', () => _push(context, const ReportsScreen())),
        _tile(context, Icons.percent, 'GST', () => _push(context, const ReportsScreen())),
        _tile(context, Icons.payments_outlined, 'Kharcha', () => _push(context, const ExpensesScreen())),
        _tile(context, Icons.shopping_cart_outlined, 'Orders', () => onGoTab(3)),
      ]),
      _group('SETTINGS', [
        _tile(context, Icons.storefront_outlined, 'Shop info', () => _push(context, const ShopProfileScreen())),
        _tile(context, Icons.group_outlined, 'Users', () => _push(context, const UsersScreen())),
        _tile(context, Icons.settings_outlined, 'Settings', () => _push(context, SettingsScreen(onPinChanged: onPinChanged))),
        _tile(context, Icons.cloud_sync_outlined, 'Sync', () => _push(context,const SyncScreen())),
        _tile(context, Icons.security, 'Security', () => _push(context,const ShopSecurity())),
        _tile(context, Icons.shield_outlined, 'Backup', null),
      ]),
    ]);
  }
}
