import '../../core/outline_icon.dart';
import '../../core/language.dart';
import 'approvals.dart';
import '../stock/operations.dart';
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
          OutlineIcon(icon, size: 48, color: kBlue),
          const SizedBox(height: 12),
          Text(tr(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(tr('Screen coming soon'), style: TextStyle(color: Color(0xFF6B7688))),
        ]),
      );
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, required this.onGoTab, required this.onPinChanged});
  final void Function(int tab) onGoTab;
  final VoidCallback onPinChanged;

  void _push(BuildContext c, Widget w) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => w));

  void _soon(BuildContext c) =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(tr('Feature coming soon'))));

  Widget _tile(BuildContext c, IconData icon, String label, VoidCallback? onTap) => SizedBox(
        width: 102,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap ?? () => _soon(c),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Theme.of(c).colorScheme.onSurface.withAlpha(12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: OutlineIcon(icon, size:26, color:onTap == null ? Theme.of(c).disabledColor : Theme.of(c).colorScheme.onSurface),
              ),
              const SizedBox(height: 6),
              Text(tr(label), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );

  Widget _group(String title, List<Widget> tiles) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
          child: Text(tr(title), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF6B7688))),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: tiles),
      ]);

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return ListView(padding: const EdgeInsets.all(16), children: [
      ValueListenableBuilder<String>(valueListenable:language,builder:(_,code,child)=>DropdownButtonFormField<String>(
        value:code,decoration:const InputDecoration(labelText:'Language · भाषा · ભાષા',prefixIcon:Icon(Icons.language)),
        items:[for(final l in languages.entries)DropdownMenuItem(value:l.key,child:Text(l.value))],
        onChanged:(v){if(v!=null)chooseLanguage(v);})),
      const SizedBox(height:16),
      Text(tr('Workspace'), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      _group('SALES & CREDIT', [
        _tile(context, Icons.receipt_long, 'New Bill', () => onGoTab(1)),
        _tile(context, Icons.history, 'Bills', () => _push(context, const BillsScreen())),
        _tile(context, Icons.menu_book_outlined, 'Udhar khata', () => _push(context, const UdharScreen(dueOnly: false))),
        _tile(context, Icons.currency_rupee, 'Payment lo', () => _push(context, const UdharScreen())),
      ]),
      _group('INVENTORY', [
        _tile(context, Icons.local_shipping_outlined, 'Suppliers & entries', () => _push(context,const ShopOperations())),
        _tile(context, Icons.inventory_2_outlined, 'Stock', () => onGoTab(2)),
        _tile(context, Icons.sell_outlined, 'Category', () => _push(context, const CategoriesScreen())),
      ]),
      _group('REPORTS & OPERATIONS', [
        _tile(context, Icons.bar_chart, 'Reports', () => _push(context, const ReportsScreen())),
        _tile(context, Icons.percent, 'GST', () => _push(context, const ReportsScreen())),
        _tile(context, Icons.payments_outlined, 'Kharcha', () => _push(context, const ExpensesScreen())),
        _tile(context, Icons.shopping_cart_outlined, 'Orders', () => onGoTab(3)),
      ]),
      _group('SETTINGS', [
        _tile(context, Icons.fact_check_outlined,'Approvals',()=>_push(context,const Approvals())),
        _tile(context, Icons.history_edu, 'Activity', () => _push(context,const ShopOperations(activity:true))),
        _tile(context, Icons.storefront_outlined, 'Shop info', () => _push(context, const ShopProfileScreen())),
        _tile(context, Icons.group_outlined, 'Users', () => _push(context, const UsersScreen())),
        _tile(context, Icons.settings_outlined, 'Settings', () => _push(context, SettingsScreen(onPinChanged: onPinChanged))),
        _tile(context, Icons.cloud_sync_outlined, 'Sync', () => _push(context,const SyncScreen())),
        _tile(context, Icons.security, 'Security', () => _push(context,const ShopSecurity())),
      ]),
    ]);
  }
}
