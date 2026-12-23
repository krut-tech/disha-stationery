import 'dart:io';

/// Install the optional Android OCR engine into the generated Flutter host.
/// Do not replace an application's own configureFlutterEngine implementation.
void installGujarati(File gradle, Directory main) {
  const marker = 'disha/gujarati';
  final hosts=main.listSync(recursive:true).whereType<File>().where(
      (f)=>f.path.endsWith('MainActivity.kt'));
  if(hosts.isEmpty)return;
  final host=hosts.single;
  var src=host.readAsStringSync().replaceAll('FlutterActivity','FlutterFragmentActivity');
  if(!src.contains(marker)){
    const hook = r'''
    override fun configureFlutterEngine(engine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(engine)
        io.flutter.plugin.common.MethodChannel(engine.dartExecutor.binaryMessenger, "disha/gujarati")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") {
                    result.notImplemented()
                } else {
                    val path = call.arguments as String
                    Thread {
                        try {
                            val text = GujaratiReader.read(applicationContext, path)
                            runOnUiThread { result.success(text) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ocr", "Gujarati OCR unavailable", null) }
                        } catch (e: LinkageError) {
                            runOnUiThread { result.error("ocr", "OCR engine unavailable", null) }
                        }
                    }.start()
                }
            }
    }
''';
    if(src.contains('configureFlutterEngine')) {
      throw StateError('Custom MainActivity: merge Gujarati channel from tool/gujarati.dart');
    }
    final declaration=RegExp(r'class\s+MainActivity\s*:\s*FlutterFragmentActivity\(\)\s*(\{)?');
    if(!declaration.hasMatch(src))throw StateError('Check MainActivity declaration');
    src=src.replaceFirstMapped(declaration,(m)=>'class MainActivity : FlutterFragmentActivity() {\n$hook${m[1]==null?"}":""}');
    host.writeAsStringSync(src);
  }
  final pkg=RegExp(r'package\s+[\w.]+').firstMatch(src)![0]!;
  File('${host.parent.path}/GujaratiReader.kt').writeAsStringSync('$pkg\n$_reader');
  if(!gradle.readAsStringSync().contains('cz.adaptech.tesseract4android:')){
    gradle.writeAsStringSync('''
repositories {
    maven {
        url = uri("https://jitpack.io")
        content { includeGroup("cz.adaptech.tesseract4android") }
    }
}
dependencies { implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0") }
''',mode:FileMode.append);
  }
}

const _reader=r'''
import android.content.Context
import android.graphics.BitmapFactory
import java.io.File
import java.net.URL
import com.googlecode.tesseract.android.TessBaseAPI

// Apache-2.0 Tesseract4Android and tesseract-ocr/tessdata_fast.
// Download only language weights. Receipt images stay on the device.
object GujaratiReader {
    private const val source = "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/87416418657359cb625c412a48b6e1d6d41c29bd/"
    @Synchronized fun read(context: Context, path: String): String {
        val root = File(context.noBackupFilesDir, "receipt-v1")
        val dir = File(root, "tessdata")
        dir.mkdirs()
        for (lang in listOf("guj","eng")) {
            val model = File(dir, lang + ".traineddata")
            if (!model.exists()) {
                val tmp = File(dir, model.name + ".part")
                try {
                    val connection = URL(source + model.name).openConnection()
                    connection.connectTimeout = 15000
                    connection.readTimeout = 30000
                    val size = connection.getInputStream().use { input ->
                        tmp.outputStream().use { output -> input.copyTo(output) }
                    }
                    check(size in 100000L..20000000L)
                    check(tmp.renameTo(model))
                } finally { tmp.delete() }
            }
        }
        val options = BitmapFactory.Options()
        options.inJustDecodeBounds = true
        BitmapFactory.decodeFile(path, options)
        check(options.outWidth.toLong()*options.outHeight in 1L..16000000L)
        val api = TessBaseAPI()
        try {
            if (!api.init(root.absolutePath, "guj+eng")) {
                dir.listFiles()?.forEach { it.delete() }
                error("Language initialization failed")
            }
            api.setPageSegMode(6)
            api.setImage(File(path))
            return api.getUTF8Text().orEmpty()
        } finally { api.recycle() }
    }
}
''';
