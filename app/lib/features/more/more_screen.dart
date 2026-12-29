import '../purchase/purchase_screen.dart';
import 'counter_tools.dart';
import 'dart:io' show Platform;
import 'notification_settings.dart';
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
          OutlineIcon(icon, size: 48, color: context.accent),
          const SizedBox(height: 12),
          Text(tr(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(tr('Screen coming soon'), style: TextStyle(color: context.hint)),
        ]),
      );
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, required this.onGoTab, required this.onPinChanged,this.can,this.owner=false,this.stock=false,this.onOrders});
  final VoidCallback? onOrders;
  final bool owner,stock;
  final bool Function(String)? can;
  bool allows(String key)=>owner||can?.call(key)==true;
  final void Function(int tab) onGoTab;
  final VoidCallback onPinChanged;

  void _push(BuildContext c, Widget w) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => w));

  void _soon(BuildContext c) =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(tr('Feature coming soon'))));

  Widget _tile(BuildContext c, IconData icon, String label, VoidCallback? onTap) {
    final (soft, strong) = c.tone(kBlueSoft, kBlue);
    return Card(margin: EdgeInsets.zero, child: InkWell(
      onTap: onTap ?? () => _soon(c),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Column(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
            child: OutlineIcon(icon, size: 22,
                color: onTap == null ? Theme.of(c).disabledColor : strong),
          ),
          const SizedBox(height: 8),
          Text(tr(label), textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w600)),
        ]),
      ),
    ));
  }

  Widget _group(String title, List<Widget> tiles) => tiles.isEmpty?const SizedBox.shrink():Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
          child: Builder(builder: (context) => Text(tr(title), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .6, color: context.hint))),
        ),
        LayoutBuilder(builder: (context, constraints) {
          const gap = 8.0;
          final scale = MediaQuery.textScalerOf(context).scale(12.5) / 12.5;
          final columns = ((constraints.maxWidth + gap) / (96 * scale.clamp(1, 2) + gap)).floor().clamp(2, 5).toInt();
          final width = ((constraints.maxWidth + gap) / columns - gap).clamp(0.0, 150.0).toDouble();
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ]);
        }),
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
      Text(tr('Workspace'), style: heading(22)),
      _group('SALES & CREDIT', [
        if(allows('billing')) _tile(context, Icons.receipt_long, 'New Bill', () => onGoTab(1)),
        if(allows('billing')) _tile(context, Icons.history, 'Bills', () => _push(context, const BillsScreen())),
        if(allows('credit')) _tile(context, Icons.menu_book_outlined, 'Udhar khata', () => _push(context, const UdharScreen(dueOnly: false))),
        if(allows('credit')) _tile(context, Icons.currency_rupee, 'Payment lo', () => _push(context, const UdharScreen())),
      ]),
      if(stock)_group('INVENTORY', [
        _tile(context, Icons.receipt_long_outlined,'Purchase invoice',()=>_push(context,const PurchaseScreen())),
        _tile(context, Icons.local_shipping_outlined, 'Suppliers & entries', () => _push(context,const ShopOperations())),
        _tile(context, Icons.inventory_2_outlined, 'Stock', () => onGoTab(2)),
        _tile(context, Icons.sell_outlined, 'Category', () => _push(context, const CategoriesScreen())),
      ]),
      _group('REPORTS & OPERATIONS', [
        if(owner)_tile(context,Icons.point_of_sale_outlined,'Day closing',()=>_push(context,const CounterTools(drawer:true))),
        if(stock)_tile(context,Icons.insights_outlined,'Stock planning',()=>_push(context,const CounterTools())),
        if(allows('reports')) _tile(context, Icons.bar_chart, 'Reports', () => _push(context, const ReportsScreen())),
        if(allows('reports')) _tile(context, Icons.percent, 'GST', () => _push(context, const ReportsScreen())),
        if(allows('expenses')) _tile(context, Icons.payments_outlined, 'Kharcha', () => _push(context, const ExpensesScreen())),
        if(allows('orders')) _tile(context, Icons.shopping_cart_outlined, 'Orders', () => onOrders?.call()),
      ]),
      _group('SETTINGS', [
        if(Platform.isAndroid||Platform.isWindows) _tile(context, Icons.notifications_outlined,notificationTitle,()=>_push(context,const NotificationSettings())),
        _tile(context, Icons.fact_check_outlined,'Approvals',()=>_push(context,const Approvals())),
        if(owner) _tile(context, Icons.timeline_outlined, 'Activity', () => _push(context,const ShopOperations(activity:true))),
        if(owner) _tile(context, Icons.storefront_outlined, 'Shop info', () => _push(context, const ShopProfileScreen())),
        if(owner) _tile(context, Icons.group_outlined, 'Users', () => _push(context, const UsersScreen())),
        _tile(context, Icons.settings_outlined, 'Settings', () => _push(context, SettingsScreen(owner:owner,can:can,onPinChanged: onPinChanged))),
        _tile(context, Icons.cloud_sync_outlined, 'Sync', () => _push(context,const SyncScreen())),
        _tile(context, Icons.shield_outlined, 'Security', () => _push(context,const ShopSecurity())),
      ]),
    ]);
  }
}
