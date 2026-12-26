import 'alerts.dart';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';
import '../core/supabase_config.dart';
import 'bill_queue.dart';

@pragma('vm:entry-point')
void counterWorker(){
  Workmanager().executeTask((task,input)async{
    WidgetsFlutterBinding.ensureInitialized();
    if(!SupabaseConfig.isSet)return true;
    try{
      // The foreground app alone rotates refresh tokens.
      await Supabase.initialize(url:SupabaseConfig.url,anonKey:SupabaseConfig.anonKey,
        authOptions:const FlutterAuthClientOptions(autoRefreshToken:false,detectSessionInUri:false));
      final session=Supabase.instance.client.auth.currentSession;
      if(session==null||session.isExpired)return true;
      ShopAlerts.quiet=true;
      String? result;
      try {
        result = await BillQueue.sync();
      } finally {
        // A queue failure must not suppress unrelated shop alerts.
        await ShopAlerts.poll(pending:result?.startsWith('Pending'));
      }
      return true;
    }catch(_){return false;}
  });
}

Future<void> scheduleSync()async{
  if(!Platform.isAndroid)return;
  try{
    await Workmanager().initialize(counterWorker);
    await Workmanager().registerPeriodicTask('disha.queue','pending-sales',
      frequency:const Duration(minutes:15),
      constraints:Constraints(networkType:NetworkType.connected));
  }catch(_){
    debugPrint('Background scheduler unavailable. Foreground retry remains active.');
  }
}
