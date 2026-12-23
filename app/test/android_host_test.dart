import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import '../tool/gujarati.dart';

void main(){
  for(final base in ['FlutterActivity','FlutterFragmentActivity']){
    test('Install OCR once into $base',(){
      final dir=Directory.systemTemp.createTempSync('host_test');
      try{
        final gradle=File('${dir.path}/build.gradle.kts')..writeAsStringSync('');
        final activity=File('${dir.path}/MainActivity.kt')..writeAsStringSync(
          'package shop.sample\nimport io.flutter.embedding.android.$base\nclass MainActivity : $base() {}');
        installGujarati(gradle,dir);
        installGujarati(gradle,dir);
        expect(activity.readAsStringSync(),contains('FlutterFragmentActivity()'));
        expect('disha/gujarati'.allMatches(activity.readAsStringSync()).length,1);
        expect('4.9.0'.allMatches(gradle.readAsStringSync()).length,1);
        expect(File('${dir.path}/GujaratiReader.kt').existsSync(),isTrue);
      } finally {dir.deleteSync(recursive:true);}
    });
  }
}
