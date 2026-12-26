import 'dart:convert';
import 'dart:io';

/// Generate only Android sender configuration, never a server credential.
void configureMessaging(File gradle, Directory main) {
  final config = File('${gradle.parent.path}/google-services.json');
  final resource = File('${main.path}/res/values/disha_fcm.xml');
  if (!config.existsSync()) {
    if (resource.existsSync()) resource.deleteSync();
    return;
  }
  final package = RegExp(r'applicationId\s*=?\s*"([^"]+)"')
      .firstMatch(gradle.readAsStringSync())?.group(1);
  final json = jsonDecode(config.readAsStringSync()) as Map;
  if (json.containsKey('private_key')) throw FormatException('Use client google-services.json only');
  final info = json['project_info'] as Map;
  final client = (json['client'] as List).where((c) =>
    c['client_info']['android_client_info']['package_name'] == package).firstOrNull;
  if (client == null || info['project_id'] != 'disha-stationary') {
    throw FormatException('Expected the disha-stationary Android configuration for $package');
  }
  final values = {
    'google_app_id': client['client_info']['mobilesdk_app_id'],
    'gcm_defaultSenderId': info['project_number'],
    'project_id': info['project_id'],
    'google_api_key': client['api_key'].first['current_key'],
  };
  if (!values.values.every((v)=>v is String && RegExp(r'^[A-Za-z0-9_:-]+$').hasMatch(v))) {
    throw FormatException('Download google-services.json again');
  }
  resource.parent.createSync(recursive:true);
  resource.writeAsStringSync(['<resources>',for(final e in values.entries)
    '<string name="${e.key}" translatable="false">${e.value}</string>', '</resources>'].join('\n'));
}
