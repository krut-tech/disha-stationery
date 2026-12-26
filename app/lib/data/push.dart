import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/supabase_config.dart';
import 'alerts.dart';

bool _backgroundReady = false;

/// The push is an opaque wake-up signal. The existing authenticated RPC
/// decides what this particular device can see and deduplicates delivery.
@pragma('vm:entry-point')
Future<void> receiveShopPush(RemoteMessage message) async {
  if (!Platform.isAndroid || message.data['kind'] != 'shop_changed' || !SupabaseConfig.isSet) return;
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    if (Firebase.app().options.projectId != 'disha-stationary') return;
    if (!_backgroundReady) {
      await Supabase.initialize(url:SupabaseConfig.url,anonKey:SupabaseConfig.anonKey,
        authOptions:const FlutterAuthClientOptions(autoRefreshToken:false,detectSessionInUri:false));
      _backgroundReady = true;
    }
    final session = Supabase.instance.client.auth.currentSession;
    if (session != null && !session.isExpired) await ShopAlerts.poll();
  } catch (_) {
    debugPrint('Background alert deferred until next sync');
  }
}

class ShopPush {
  static bool _ready=false, _starting=false;
  static String? _registered;
  static DateTime? _last;
  static final registered=ValueNotifier<bool>(false);
  static Future<void> start() async {
    if (!Platform.isAndroid || _starting || _ready) return;
    _starting=true;
    try {
      await Firebase.initializeApp();
      if(Firebase.app().options.projectId!='disha-stationary')return;
      FirebaseMessaging.onBackgroundMessage(receiveShopPush);
      FirebaseMessaging.onMessage.listen((event){
        if(event.data['kind']=='shop_changed') unawaited(ShopAlerts.poll());
      });
      FirebaseMessaging.instance.onTokenRefresh.listen((_)=>unawaited(register(force:true)),
        onError:(Object _) => registered.value=false);
      _ready=true;
      await register();
    } catch (_) {
      debugPrint('Push unavailable, keeping local alerts');
    } finally {_starting=false;}
  }

  static bool _busy=false;
  static Future<void> register({bool force=false}) async {
    if(!Platform.isAndroid || !_ready || _busy)return;
    final uid=ShopAlerts.user;
    if(uid==null)return;
    if(!force && _registered==uid && _last!=null &&
        DateTime.now().difference(_last!)<const Duration(hours:12))return;
    _busy=true;
    try {
      await ShopAlerts.setup();
      if(await ShopAlerts.android?.areNotificationsEnabled()!=true)return;
      final token=await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds:12));
      if(token==null||uid!=ShopAlerts.user)return;
      await ShopAlerts.db.rpc('register_shop_push',params:{'p_token':token})
        .timeout(const Duration(seconds:10));
      if(uid!=ShopAlerts.user)return;
      registered.value=true;
      _registered=uid;
      _last=DateTime.now();
    }catch(_){
      registered.value=false;
    }finally{_busy=false;}
  }

  static void signedOut(){
    registered.value=false;
    _registered=null;
    _last=null;
  }
}
