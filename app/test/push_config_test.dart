import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import '../tool/firebase_android.dart';

void main(){
  test('Generate local Android push resources only for the right package',(){
    final dir=Directory.systemTemp.createTempSync('firebase_host');
    addTearDown(()=>dir.deleteSync(recursive:true));
    final gradle=File('${dir.path}/build.gradle.kts')..writeAsStringSync('applicationId = "com.example.disha_app"');
    final cfg=File('${dir.path}/google-services.json');
    final xml=File('${dir.path}/res/values/disha_fcm.xml');
    configureMessaging(gradle,dir);
    expect(xml.existsSync(),false);
    cfg.writeAsStringSync('{"project_info":{"project_number":"123","project_id":"disha-stationary"},"client":[{"client_info":{"android_client_info":{"package_name":"com.example.disha_app"},"mobilesdk_app_id":"1:123:android:abc"},"api_key":[{"current_key":"sample"}]}]}');
    configureMessaging(gradle,dir);
    expect(xml.readAsStringSync(),contains('1:123:android:abc'));
    gradle.writeAsStringSync('applicationId = "wrong.app"');
    expect(()=>configureMessaging(gradle,dir),throwsFormatException);
    cfg.deleteSync();
    configureMessaging(gradle,dir);
    expect(xml.existsSync(),false);
  });
}
