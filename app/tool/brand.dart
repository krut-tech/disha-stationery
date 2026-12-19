// Run after generating native folders with flutter create.
import 'dart:io';

void main() {
  final win = File('windows/runner/resources/app_icon.ico');
  if (win.existsSync()) File('assets/disha.ico').copySync(win.path);
  final res = Directory('android/app/src/main/res');
  if (!res.existsSync()) return;
  final manifest=File('android/app/src/main/AndroidManifest.xml');
  if(manifest.existsSync()){
    final xml=manifest.readAsStringSync();
    if(!xml.contains('android.permission.USE_BIOMETRIC')){
      manifest.writeAsStringSync(xml.replaceFirst('<application','<uses-permission android:name="android.permission.USE_BIOMETRIC"/>\n    <application'));
    }
  }
  for(final f in res.parent.listSync(recursive:true).whereType<File>()){
    if(f.path.endsWith('MainActivity.kt')||f.path.endsWith('MainActivity.java')){
      f.writeAsStringSync(f.readAsStringSync().replaceAll('FlutterActivity','FlutterFragmentActivity'));
    }
    if(f.path.endsWith('launch_background.xml')){
      f.writeAsStringSync('<layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item><shape android:shape="rectangle"><solid android:color="#0B4AA8"/></shape></item></layer-list>');
    }
    if(f.path.endsWith('styles.xml')){
      final xml=f.readAsStringSync();
      if(!xml.contains('android:windowSplashScreenBackground')){
        f.writeAsStringSync(xml.replaceFirst('<item name="android:windowBackground">','<item name="android:windowSplashScreenBackground">#0B4AA8</item>\n        <item name="android:windowBackground">'));
      }
    }
  }
  for (final dir in res.listSync().whereType<Directory>()) {
    final target = File('${dir.path}/ic_launcher.png');
    if (target.existsSync()) File('assets/disha.png').copySync(target.path);
  }
}
