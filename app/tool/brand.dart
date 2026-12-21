// Run after generating native folders with flutter create.
import 'dart:io';

void main() {
  final win = File('windows/runner/resources/app_icon.ico');
  if (win.existsSync()) File('assets/disha.ico').copySync(win.path);
  final res = Directory('android/app/src/main/res');
  if (!res.existsSync()) return;
  File('android/app/src/main/res/values/disha_colors.xml').writeAsStringSync('<resources><color name="disha_launch">#E4F3FF</color></resources>');
  // Include the Hindi recognizer in both generated and existing Android hosts.
  for(final suffix in ['.kts','']){
    final file=File('android/app/build.gradle$suffix');
    if(!file.existsSync())continue;
    if(!file.readAsStringSync().contains('com.google.mlkit:text-recognition-devanagari:')){
      file.writeAsStringSync('\ndependencies { implementation("com.google.mlkit:text-recognition-devanagari:16.0.1") }\n',mode:FileMode.append);
    }
    // The plugin references all scripts. Only Latin and Devanagari are bundled.
    // Keep R8 checks enabled for every class except the six unused options.
    const rulesName = 'disha-ocr.pro';
    final rules = StringBuffer();
    for (final script in ['Chinese', 'Japanese', 'Korean']) {
      final options = 'com.google.mlkit.vision.text.${script.toLowerCase()}.${script}TextRecognizerOptions';
      rules.writeln('-dontwarn $options');
      rules.writeln('-dontwarn $options' r'$Builder');
    }
    File('android/app/$rulesName').writeAsStringSync(rules.toString());
    if (!file.readAsStringSync().contains(rulesName)) {
      file.writeAsStringSync(
        '\nandroid.buildTypes.getByName("release").proguardFile(file("$rulesName"))\n',
        mode: FileMode.append,
      );
    }
    break;
  }
  final manifest=File('android/app/src/main/AndroidManifest.xml');
  if(manifest.existsSync()){
    var xml = manifest.readAsStringSync();
    for (final permission in ['USE_BIOMETRIC', 'INTERNET']) {
      final name = 'android.permission.$permission';
      if (!xml.contains(name)) {
        xml = xml.replaceFirst('<application', '<uses-permission android:name="$name"/>\n    <application');
      }
    }
    manifest.writeAsStringSync(xml);
  }
  for(final f in res.parent.listSync(recursive:true).whereType<File>()){
    if(f.path.endsWith('MainActivity.kt')||f.path.endsWith('MainActivity.java')){
      f.writeAsStringSync(f.readAsStringSync().replaceAll('FlutterActivity','FlutterFragmentActivity'));
    }
    if(f.path.endsWith('launch_background.xml')){
      final xml=f.readAsStringSync();
      if(xml.contains('@android:color/white') || xml.contains('?android:colorBackground')){
        f.writeAsStringSync(xml.replaceAll('@android:color/white','@color/disha_launch').replaceAll('?android:colorBackground','@color/disha_launch'));
      }
    }
    if(f.path.endsWith('styles.xml')){
      final xml=f.readAsStringSync();
      if(xml.contains('android:windowSplashScreenBackground">#0B4AA8')){
        f.writeAsStringSync(xml.replaceAll('android:windowSplashScreenBackground">#0B4AA8',
            'android:windowSplashScreenBackground">@color/disha_launch'));
      }else if(!xml.contains('android:windowSplashScreenBackground')){
        f.writeAsStringSync(xml.replaceFirst('<item name="android:windowBackground">','<item name="android:windowSplashScreenBackground">@color/disha_launch</item>\n        <item name="android:windowBackground">'));
      }
    }
  }
  for (final dir in res.listSync().whereType<Directory>()) {
    final target = File('${dir.path}/ic_launcher.png');
    if (target.existsSync()) File('assets/disha.png').copySync(target.path);
  }
}
