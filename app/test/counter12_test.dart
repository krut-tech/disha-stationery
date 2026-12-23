import 'package:disha_app/features/more/counter_tools.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/features/stock/receipt_parser.dart';
import 'package:disha_app/features/billing/bill_draft.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/data/bill_models.dart';

void main(){
  test('Count cash separately from UPI and credit',(){expect(expectedCash({'Cash sales':5000,'Cash collected':500,'UPI sales':3500,'New credit':1000},2000,300,0),7200);});
  for(final unit in ['રીમ','સેટ','रोल','Ream','Bundle','Set','Roll','Sheet','Pkt.','NOS.','DZN']){
    test('2 $unit at 120 must not become 120 pieces',(){
      final item=ParsedReceipt('8901234567890 Paper 2 $unit 120 240',[]).items.single;
      expect(item.quantity,'2');
      expect(item.price,'120');
      item.retail='140';item.tax='0';item.factor='10';
      expect(item.payload()['barcode'],'8901234567890');
      expect(item.units,unit=='DZN'?24:unit=='Pkt.'?20:2);
    });
  }
  test('Unrecognized pack cannot become quantity',(){
    expect(ParsedReceipt('Paper 2 crates 120 240',[]).skipped,isNotEmpty);
  });
  test('Discount survives customer, hold, GST change and clear',(){
    final p=Product.fromMap({'id':'a','name':'Pen','stock':3,'retail_price':100,'gst_rate':18});
    final d=BillDraft()..gst=true..add(p);
    d.setRate(d.cart.first,90);
    final c=Customer(id:'c',name:'Customer',wholesale:false,creditLimit:0,balance:0);
    d.setCustomer(c);
    expect(d.total,90);
    final copy=BillDraft()..restore(jsonDecode(d.snapshot()),[p],c);
    copy.setCustomer(c);
    expect(copy.total,90);
    expect(copy.setGst(false),isNotNull);
    expect(copy.gst,isTrue);
    copy.paidCtl.text='30';copy.setFull(false);copy.clearCart();
    expect(copy.cust,isNull);expect(copy.paidCtl.text,isEmpty);expect(copy.full,isTrue);
    copy.dispose();d.dispose();
  });
}
