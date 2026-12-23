import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/features/more/sync_screen.dart';

void main(){
  test('Pending sale sums units and keeps paise without exposing request data',(){
    final line=pendingSummary({'p_items':[{'qty':2,'product_id':'private'},{'qty':4}],'p_paid':32.75});
    expect(line,contains('6'));
    expect(line,contains('32.75'));
    expect(line,isNot(contains('private')));
  });
  test('Stock correction shows resulting count',(){
    expect(pendingSummary({'p_kind':'stock','p_body':{'name':'Pen','expected':21,'delta':-2}}),'Pen · 21 → 19');
  });
  test('Pending collection does not show customer identifiers',(){
    final line=pendingSummary({'p_kind':'payment','p_body':{'customer':'hidden','mode':'upi','amount':90}});
    expect(line,contains('90'));
    expect(line,isNot(contains('hidden')));
  });
}
