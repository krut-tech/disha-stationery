import 'dart:convert';
import 'dart:io';

class SupabaseConfig {
  static String _url = const String.fromEnvironment('SUPABASE_URL');
  static String _key = const String.fromEnvironment('SUPABASE_ANON_KEY');
  static String get url => _url;
  static String get anonKey => _key;
  static bool get isSet => url.isNotEmpty && anonKey.isNotEmpty;

  // A local build with embedded configuration never reads an override.
  static Future<void> loadWindowsConfig() async {
    if (!Platform.isWindows || _url.isNotEmpty || _key.isNotEmpty) return;
    final config = File.fromUri(File(Platform.resolvedExecutable).uri.resolve('dart_defines.json'));
    try {
      final data = jsonDecode(await config.readAsString()) as Map;
      final uri = Uri.parse(data['SUPABASE_URL'] as String);
      final key = (data['SUPABASE_ANON_KEY'] as String).trim();
      if (uri.scheme != 'https' || !uri.host.endsWith('.supabase.co') ||
          uri.userInfo.isNotEmpty || uri.host.contains('your-project-ref')) return;
      if (!key.startsWith('sb_publishable_')) {
        final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(key.split('.')[1]))));
        if (claims['role'] != 'anon') return;
      }
      _url = uri.origin;
      _key = key;
    } catch (_) {
      // Keep the configuration help screen available for a missing or invalid file.
    }
  }
}
