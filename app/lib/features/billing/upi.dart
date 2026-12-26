import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import '../../core/language.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';

class _Code extends CustomPainter {
  _Code(String data):image=QrImage(QrCode.fromData(data:data,errorCorrectLevel:QrErrorCorrectLevel.M));
  final QrImage image;
  @override
  void paint(Canvas canvas,Size size){
    final unit=size.shortestSide/(image.moduleCount+8);
    final ink=Paint()..isAntiAlias=false..color=Colors.black;
    for(var y=0;y<image.moduleCount;y++){
      for(var x=0;x<image.moduleCount;x++){
        if(image.isDark(y,x))canvas.drawRect(Rect.fromLTWH((x+4)*unit,(y+4)*unit,unit,unit),ink);
      }
    }
  }
  @override
  bool shouldRepaint(_Code old)=>old.image!=image;
}

Widget upiImage(String link)=>AspectRatio(aspectRatio:1,child:ColoredBox(color:Colors.white,child:CustomPaint(painter:_Code(link))));

Future<bool?> showUpi(BuildContext context,double amount,{bool confirm=false,String note='Counter',ShopInfo? shop})async{
  if(!amount.isFinite||amount<=0||r2(amount)!=amount){
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Enter a valid amount'))));return null;
  }
  try{
    final s=shop??await BillRepo.shop();
    if(!context.mounted)return null;
    final link=s.paymentLink(amount,note);
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('UPI · ${money(amount)}',textAlign:TextAlign.center),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(link==null)Text(tr('Set UPI ID in More → Shop info')) else ...[
          Text(s.name,textAlign:TextAlign.center),
          upiImage(link),
          SelectableText(s.upiId),const SizedBox(height:12),Text(tr('Check your bank before marking paid.')),
        ],
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Close'))),
        if(confirm&&link!=null)FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Payment received')))]));
  }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Check connection'))));}
  return null;
}

Future<bool> verifyUpi(BuildContext context,double amount)async=>await showDialog<bool>(
  context:context,builder:(ctx)=>AlertDialog(title:Text('UPI · ${money(amount)}'),
    content:Text(tr('Check your bank before marking paid.')),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('Cancel'))),
    FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Payment received')))]))??false;
