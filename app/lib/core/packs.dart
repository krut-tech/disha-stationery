import 'outline_icon.dart';
import 'language.dart';
import 'package:flutter/material.dart';
import '../data/models.dart';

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
