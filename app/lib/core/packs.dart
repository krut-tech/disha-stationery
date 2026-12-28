import 'outline_icon.dart';
import 'language.dart';
import 'package:flutter/material.dart';
import '../data/models.dart';
import '../data/bill_models.dart' show money;
import 'theme.dart';

Widget productImage(Product p,double size){
  final fallback=OutlineIcon(Icons.inventory_2_outlined,size:size*.7,color:Colors.blueGrey);
  return SizedBox.square(dimension:size,child:(p.imageUrl??'').startsWith('https://')
    ?ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.network(p.imageUrl!,fit:BoxFit.contain,
      cacheWidth:220,errorBuilder:(_,error,stack)=>fallback)):fallback);
}

class PackPicker extends StatelessWidget{
  const PackPicker(this.p,this.value,this.change,{super.key});
  final Product p;
  final String? value;
  final ValueChanged<String?> change;
  @override
  Widget build(BuildContext context)=>DropdownButton<String>(
    isExpanded:true,value:p.packs.containsKey(value)?value:p.packs.keys.first,
    onChanged:change,items:[for(final e in p.packs.entries)
      DropdownMenuItem(value:e.key,child:Text('${tr(e.key)} × ${e.value} ${p.unit}'))]);
}

/// How [qty] pieces split into boxes, packets and loose pieces.
Map<String,int> splitPacks(Product p,int qty){
  final out=<String,int>{};
  var left=qty;
  for(final name in const ['Box','Packet']){
    final size=p.packs[name];
    if(size==null||size<2)continue;
    out[name]=left~/size;
    left%=size;
  }
  out[p.pieces?'Piece':p.unit]=left;
  return out;
}

/// "1 Box + 2 Piece", or '' when no whole box or packet is in [qty].
String packSummary(Product p,int qty){
  final parts=splitPacks(p,qty);
  if((parts['Box']??0)==0&&(parts['Packet']??0)==0)return '';
  return [for(final e in parts.entries) if(e.value>0) '${e.value} ${tr(e.key)}'].join(' + ');
}

/// Quantity by box, packet, dozen and piece together. Returns total pieces (0 removes).
Future<int?> askPackQuantity(BuildContext context,Product p,int current,double rate)=>
  showModalBottomSheet<int>(context:context,isScrollControlled:true,useSafeArea:true,
    builder:(_)=>_PackSheet(p,current,rate));

class _PackSheet extends StatefulWidget{
  const _PackSheet(this.p,this.current,this.rate);
  final Product p;
  final int current;
  final double rate;
  @override
  State<_PackSheet> createState()=>_PackSheetState();
}

class _PackSheetState extends State<_PackSheet>{
  late final List<MapEntry<String,int>> units=widget.p.packs.entries.toList()
    ..sort((a,b)=>b.value.compareTo(a.value));
  late final Map<String,TextEditingController> fields;

  @override
  void initState(){
    super.initState();
    final start=splitPacks(widget.p,widget.current);
    fields={for(final u in units)u.key:TextEditingController(text:'${start[u.key]??0}')};
  }

  @override
  void dispose(){
    for(final c in fields.values){c.dispose();}
    super.dispose();
  }

  /// Null while any box holds something that is not a whole number.
  int? get total{
    var sum=0;
    for(final u in units){
      final text=fields[u.key]!.text.trim();
      final n=text.isEmpty?0:int.tryParse(text);
      if(n==null||n<0||n>1000000)return null;
      sum+=n*u.value;
    }
    return sum;
  }

  void _step(String key,int by){
    final next=(int.tryParse(fields[key]!.text.trim())??0)+by;
    if(next<0)return;
    setState(()=>fields[key]!.text='$next');
  }

  void _done(){
    final n=total;
    if(n!=null&&n<=widget.p.stock)Navigator.pop(context,n);
  }

  @override
  Widget build(BuildContext context){
    final p=widget.p,n=total,over=n!=null&&n>p.stock;
    return SingleChildScrollView(
      padding:EdgeInsets.fromLTRB(20,20,20,16+MediaQuery.viewInsetsOf(context).bottom),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(p.name,style:heading(20)),
        Text('${tr('Stock')} ${p.stock} ${p.unit}',style:TextStyle(color:context.hint,fontSize:13)),
        const SizedBox(height:12),
        for(final u in units) Padding(padding:const EdgeInsets.only(bottom:10),child:Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(tr(u.key),style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15)),
            Text(u.value==1?money(widget.rate):'${u.value} ${p.unit} · ${money(widget.rate*u.value)}',
              style:TextStyle(color:context.hint,fontSize:12)),
          ])),
          IconButton.outlined(onPressed:()=>_step(u.key,-1),icon:const Icon(Icons.remove)),
          SizedBox(width:72,child:Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:TextField(
            controller:fields[u.key],textAlign:TextAlign.center,keyboardType:TextInputType.number,
            decoration:const InputDecoration(isDense:true),
            onTap:()=>fields[u.key]!.selection=TextSelection(baseOffset:0,extentOffset:fields[u.key]!.text.length),
            onChanged:(_)=>setState((){}),onSubmitted:(_)=>_done()))),
          IconButton.filled(onPressed:()=>_step(u.key,1),icon:const Icon(Icons.add)),
        ])),
        if(n==null||over) Padding(padding:const EdgeInsets.only(bottom:8),
          child:Text(tr('Check quantity and available stock'),style:const TextStyle(color:kRed,fontWeight:FontWeight.w600))),
        SizedBox(height:54,child:FilledButton(
          onPressed:n==null||over?null:_done,
          child:FittedBox(child:Text(n==null?'OK':'OK · $n ${p.unit} · ${money(widget.rate*n)}',
            style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700))))),
      ]));
  }
}
