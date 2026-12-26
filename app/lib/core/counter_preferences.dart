import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum CounterOption {
  billingView(['Grid','List']),
  stockView(['List','Grid']),
  stockFilter(['All','Low stock','Out of stock']),
  quickSale(['On','Off']),
  scanSound(['On','Off']),
  vibration(['On','Off']),
  printSize(['Ask every time','A4','Thermal 80 mm']),
  pdfSize(['A4','Thermal 80 mm']),
  pickup(['Today','Tomorrow','In 2 days','In 7 days']),
  idle(['5 minutes','2 minutes','1 minute']),
  background(['60 seconds','30 seconds','15 seconds','Immediately']);

  const CounterOption(this.choices);
  final List<String> choices;
}

typedef Opt = CounterOption;

class CounterPreferences extends ChangeNotifier {
  static const key='counter_preferences_v1';
  static const _storage=FlutterSecureStorage();
  final Map<Opt,String> _values={};
  bool _saving=false;
  String operator [](Opt option)=>_values[option]??option.choices.first;
  bool enabled(Opt option)=>this[option]=='On';
  Duration get idle=>Duration(minutes:int.parse(this[Opt.idle].split(' ').first));
  Duration get background=>Duration(seconds:int.tryParse(this[Opt.background].split(' ').first)??0);
  String get stockFilter=>switch(this[Opt.stockFilter]){
    'Low stock'=>'low','Out of stock'=>'empty',_=>'all'
  };
  DateTime pickupDay(DateTime now){
    final days=switch(this[Opt.pickup]){'Tomorrow'=>1,'In 2 days'=>2,'In 7 days'=>7,_=>0};
    return DateTime(now.year,now.month,now.day+days);
  }

  Future<void> load() async {
    final raw=await _storage.read(key:key);
    if(raw==null||_saving||_values.isNotEmpty)return;
    try{
      final decoded=jsonDecode(raw);
      if(decoded is! Map)return;
      for(final option in Opt.values){
        final choice=decoded[option.name];
        if(choice is String && option.choices.contains(choice))_values[option]=choice;
      }
      notifyListeners();
    }on FormatException{return;}
  }

  Future<void> set(Opt option,String choice){
    if(!option.choices.contains(choice))throw ArgumentError.value(choice);
    return _save({..._values,option:choice});
  }

  // Reset operational defaults only. Preserve security timers and account data.
  Future<void> reset()=>_save({Opt.idle:this[Opt.idle],Opt.background:this[Opt.background]});

  Future<void> _save(Map<Opt,String> next)async{
    if(_saving)throw StateError('Save in progress');
    _saving=true;
    try{
      await _storage.write(key:key,value:jsonEncode({for(final e in next.entries)e.key.name:e.value}));
      _values..clear()..addAll(next);
      notifyListeners();
    }finally{_saving=false;}
  }
}

final counterPrefs=CounterPreferences();
