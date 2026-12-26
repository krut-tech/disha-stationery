import 'package:flutter/material.dart';
import '../../core/language.dart';
import '../../data/repo.dart';
import '../../data/ops_repo.dart' show ymd;
import '../stock/receipt_parser.dart';
import '../stock/receipt_review.dart';

/// Manual and scanned deliveries share validation and duplicate protection.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key});
  @override
  State<PurchaseScreen> createState()=>_PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen>{
  late Future<Widget> form=load();
  Future<Widget> load() async {
    final (products,categories)=await Repo.catalog();
    final receipt=ParsedReceipt('',products)..date=ymd(DateTime.now());
    receipt.items.add(ReceiptLine(''));
    return ReceiptReview(receipt,products,categories);
  }
  @override
  Widget build(BuildContext context)=>FutureBuilder<Widget>(future:form,builder:(c,s){
    if(s.hasData)return s.requireData;
    return Scaffold(appBar:AppBar(title:Text(tr('Purchase invoice'))),
      body:Center(child:s.hasError?TextButton(onPressed:()=>setState((){form=load();}),
        child:Text(tr('Retry'))):const CircularProgressIndicator()));
  });
}
