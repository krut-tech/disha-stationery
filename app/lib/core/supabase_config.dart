/// Values come from --dart-define-from-file=dart_defines.json (never commit that file).
class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get isSet => url.isNotEmpty && anonKey.isNotEmpty;
}
