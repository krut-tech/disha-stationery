import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'language.dart';

const dashboardSections=['Sales','Tasks','Insights','Last 7 days','Shortcuts'];
final hiddenSections=ValueNotifier<Set<String>>({});
const _store=FlutterSecureStorage();
const _key='dashboard.hidden';

Future<void> loadDashboard()async{
  final before=hiddenSections.value;
  final raw=await _store.read(key:_key);
  if(raw!=null && identical(before,hiddenSections.value)){
    hiddenSections.value=raw.split('|').where(dashboardSections.contains).toSet();
  }
}

Future<void> editDashboard(BuildContext context)async{
  final draft={...hiddenSections.value};
  final save=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,
    builder:(ctx)=>StatefulBuilder(builder:(_,update)=>SafeArea(child:ListView(
      shrinkWrap:true,padding:const EdgeInsets.all(16),children:[
        Text(tr('Dashboard widgets'),style:Theme.of(ctx).textTheme.titleLarge),
        for(final section in dashboardSections)
          CheckboxListTile(title:Text(tr(section)),value:!draft.contains(section),
            onChanged:(on)=>update((){
              if(on==true){draft.remove(section);}else{draft.add(section);}
            })),
        FilledButton(onPressed:draft.length==dashboardSections.length?null:()=>Navigator.pop(ctx,true),
          child:Text(tr('Save'))),
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('Cancel'))),
      ]))));
  if(save!=true)return;
  try{
    await _store.write(key:_key,value:draft.join('|'));
    hiddenSections.value=draft;
  }catch(_){
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Could not save settings'))));
  }
}
