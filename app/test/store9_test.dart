import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_draft.dart';
import 'package:disha_app/core/language.dart';

void main(){
  test('Pack conversions preserve base unit totals and stock limits',(){
    final raw={'id':'x','name':'Pen','packet_size':6,'box_size':48,'stock':48,'retail_price':5};
    final p=Product.fromMap(raw);
    expect(p.packs,{'Piece':1,'Packet':6,'Dozen':12,'Box':48});
    expect(Product.fromMap({...raw,'unit':'box'}).packs,{'box':1});
    final d=BillDraft()..add(p);
    d.setQty(d.cart.single,p.packs['Dozen']!);
    expect(d.total,60);
    expect(d.setQty(d.cart.single,49),isNotNull);
    d.dispose();
  });
  test('Invoice settings survive round trip and old profiles',(){
    final s=ShopInfo.fromMap(ShopInfo(accent:0xff006658,footer:'Visit again',logo:'AA==').toMap());
    expect(s.footer,'Visit again');expect(s.accent,0xff006658);expect(s.logo,'AA==');
    expect(ShopInfo.fromMap({}).logo,isEmpty);
  });
  test('Counter language fallback preserves unknown keys',(){
    addTearDown(()=>language.value='en');
    language.value='hi';expect(tr('Billing'),'बिलिंग');
    language.value='gu';expect(tr('Stock'),'સ્ટોક');
    expect(tr('INV-03'),'INV-03');
  });
}
