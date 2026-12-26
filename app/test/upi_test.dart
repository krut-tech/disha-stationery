import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final shop=ShopInfo(name:'Disha & Sons',upiId:'example@bank');
  BillRow sale(bool gst,{double received=400,String? cancel})=>BillRow(
    id:'1',billNo:'B/1',isGst:gst,total:1000.25,paid:200,received:received,
    createdAt:DateTime(2026),cancelReason:cancel);
  test('No payment request on cancelled, settled or unconfigured invoices',(){
    expect(shop.invoiceLink(sale(true,received:1000.25)),isNull);
    expect(shop.invoiceLink(sale(true,cancel:'void')),isNull);
    expect(ShopInfo().invoiceLink(sale(false)),isNull);
    expect(ShopInfo.validUpi('abc@bank&am=1'),isFalse);
    expect(shop.paymentLink(double.nan,'test'),isNull);
  });
  test('Shared bill uses the current balance link instead of a stale direct payment',()async{
    const url='https://example.invalid/functions/v1/bill-payment?t=example';
    final b=BillFull(bill:sale(false),items:[BillItemRow(name:'Paper',unit:'pcs',qty:1,rate:1000.25,gstRate:0)]);
    final text=billText(b,shop,liveUrl:url);
    expect(text,contains(url));expect(text,isNot(contains('upi://pay')));
    for(final paper in BillPaper.values){
      final bytes=await buildBillPdf(b,shop,paper,'retail',liveUrl:url);
      expect(String.fromCharCodes(bytes),contains('/URI'));
    }
  });
  for(final gst in [true,false]){
    test('QR encodes current outstanding paise and safe name GST=$gst',(){
      final data=ShopInfo.fromMap(shop.toMap()).invoiceLink(sale(gst))!;
      expect(Uri.parse(data).queryParameters,{'pa':'example@bank','pn':'Disha & Sons','tn':'Bill B/1','am':'600.25','cu':'INR'});
      expect(QrImage(QrCode.fromData(data:data,errorCorrectLevel:QrErrorCorrectLevel.M)).moduleCount,greaterThan(20));
    });
    for(final paper in BillPaper.values){
      test('Due invoice PDF with QR $gst $paper',()async{
        final b=BillFull(bill:sale(gst),items:[BillItemRow(name:'Paper',unit:'pcs',qty:1,rate:1000.25,gstRate:gst?12:0)]);
        expect(billText(b,shop),contains('am=600.25'));
        final bytes=await buildBillPdf(b,shop,paper,'retail');
        expect(RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)).length,1);
      });
    }
  }
}
