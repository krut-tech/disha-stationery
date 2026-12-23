import 'package:disha_app/features/orders/pickup.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/data/ops_repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  test('Pickup keeps counter contact and date separate from website address',(){
    final row=OrderRow.fromMap({'id':12,'source':'counter','pickup_name':'Sample','pickup_phone':'9000000000',
      'pickup_on':'2027-01-03','address':{'note':'After 5'},'total':12,'created_at':'2026-12-23','pickup_bill':'abc'});
    expect(row.custName,'Sample');expect(row.pickup!.day,3);expect(row.addressLines,['After 5']);expect(row.billId,'abc');
  });
  test('Website orders retain linked customer',(){
    final row=OrderRow.fromMap({'id':12,'source':'web','customers':{'name':'Customer'},'total':40,'created_at':'2026-12-23'});
    expect(row.pickup,isNull);expect(row.custName,'Customer');
  });
  test('Bulk uses wholesale prices with retail fallback',(){
    Product item(double? price)=>Product(id:'1',name:'Pen',gstRate:0,purchasePrice:4,retailPrice:10,stock:5,
      wholesalePrice:price,minStock:2,unit:'pcs',visibleOnWeb:false,active:true);
    expect(pickupRate(item(8),true),8);expect(pickupRate(item(null),true),10);expect(pickupRate(item(8),false),10);
  });
}
