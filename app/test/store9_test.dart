import 'package:disha_app/features/billing/bill_pdf.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_draft.dart';
import 'package:disha_app/core/language.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  for(final gst in [true,false]){
    test('Branded A4 and receipt rendering GST=$gst',()async{
      final b=BillFull(bill:BillRow(id:'1',billNo:'TEST',isGst:gst,total:118,paid:30,createdAt:DateTime(2026)),
        items:[BillItemRow(name:'Pen',unit:'pcs',qty:2,rate:59,gstRate:gst?18:0)]);
      for(final paper in BillPaper.values){
        final bytes=await buildBillPdf(b,ShopInfo(footer:'Visit again',accent:0xff006658),paper,'retail');
        expect(bytes.take(4),[37,80,68,70]);
      }
      expect(b.bill.due,88);
    });
  }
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
  test('Draft restores payment fields, customer name and quantities, rejects missing items',(){
    final p=Product.fromMap({'id':'9','name':'Pencil','stock':14,'retail_price':10});
    final draft=BillDraft()..add(p)..add(p)..full=false..percent=10;
    draft.walkInCtl.text='Sample';
    draft.paidCtl.text='7';
    final encoded=jsonDecode(draft.snapshot());
    final restored=BillDraft();
    expect(()=>restored.restore(encoded,[],null),throwsStateError);
    restored.restore(encoded,[p],null);
    expect(restored.qtyOf('9'),2);expect(restored.walkInCtl.text,'Sample');
    expect(restored.due,11);
    expect(()=>restored.restore(encoded,[p],null),throwsStateError);
    restored.dispose();draft.dispose();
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
