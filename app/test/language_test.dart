import 'package:disha_app/core/language.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/auth/email_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  tearDown(()=>language.value='en');
  test('Legacy server messages localize only known error formats',(){
    language.value='gu';
    expect(localizeServerMessage('Select a customer for udhar'),'ઉધાર માટે ગ્રાહક પસંદ કરો');
    expect(localizeServerMessage('Amount is more than udhar baaki (90.50)'),'ચુકવણી બાકી રકમ કરતાં વધારે છે (90.50)');
    expect(localizeServerMessage('Udhar Stores'),'Udhar Stores');
  });
  for(final (code,login,received,balance) in [
    ('en','Login','Received','Balance due'),
    ('hi','लॉग इन करें','प्राप्त राशि','बकाया राशि'),
    ('gu','લૉગ ઇન કરો','મળેલી રકમ','બાકી રકમ'),
  ]){
    testWidgets('Login in $code',(tester)async{
      language.value=code;
      await tester.pumpWidget(const MaterialApp(home:EmailLoginScreen()));
      expect(find.text(login),findsOneWidget);
      expect(find.text('Password bhool gaye?'),findsNothing);
    });
    test('Shared invoice in $code preserves values and names',(){
      language.value=code;
      final bill=BillFull(custName:'Fenil',bill:BillRow(id:'1',billNo:'INV-3',isGst:false,
        total:100,paid:10,createdAt:DateTime(2026,12,19)),
        items:[BillItemRow(name:'Blue pen',unit:'pcs',qty:10,rate:10,gstRate:0)]);
      final text=billText(bill,ShopInfo());
      for(final expected in ['Fenil','Blue pen','INV-3','19/12/2026','$received: ₹10','$balance: ₹90']){
        expect(text,contains(expected));
      }
      expect(text, isNot(matches(RegExp(r'baaki|udhar|dhanyavaad|mila',caseSensitive:false))));
    });
  }
}
