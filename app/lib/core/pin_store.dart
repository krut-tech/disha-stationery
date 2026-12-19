import 'dart:convert';
import 'dart:io' show Platform;
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-local PIN lock. This only locks the app on this device.
/// Real security for data is the Supabase login plus the RLS rules on the server.
class PinStore {
  PinStore._();

  static const _s = FlutterSecureStorage();
  static const maxFails = 5;
  static const _kHash = 'pin_hash';
  static const _kSalt = 'pin_salt';
  static const _kOn = 'pin_on';
  static const _kFails = 'pin_fails';

  static Future<bool> isEnabled() async =>
      (await _s.read(key: _kOn)) == '1' && (await _s.read(key: _kHash)) != null;

  static Future<bool> biometricEnabled() async => Platform.isAndroid && await _s.read(key:'pin_bio')=='1';
  static Future<bool> authenticateBio() async {
    try {
      if(!Platform.isAndroid || !await isEnabled()) return false;
      return await LocalAuthPlatform.instance.authenticate(authMessages:const [AndroidAuthMessages()],localizedReason:'Unlock Disha Stationery',
          options:const AuthenticationOptions(biometricOnly:true,stickyAuth:true));
    } catch(_){return false;}
  }
  static Future<void> setBio(bool enabled) => _s.write(key:'pin_bio',value:enabled?'1':'0');

  static Future<void> setPin(String pin) async {
    await setBio(false);
    final rnd = Random.secure();
    final salt = base64.encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
    await _s.write(key: _kSalt, value: salt);
    await _s.write(key: _kHash, value: _hash(pin, salt));
    await _s.write(key: _kOn, value: '1');
    await _s.write(key: _kFails, value: '0');
  }

  static Future<void> disable() async {
    await setBio(false);
    await _s.delete(key: _kHash);
    await _s.delete(key: _kSalt);
    await _s.write(key: _kOn, value: '0');
    await _s.write(key: _kFails, value: '0');
  }

  static Future<void> clearAll() => disable();

  static Future<({bool ok, int left})> verify(String pin) async {
    final salt = await _s.read(key: _kSalt);
    final hash = await _s.read(key: _kHash);
    if (salt == null || hash == null) return (ok: false, left: 0);
    if (_hash(pin, salt) == hash) {
      await _s.write(key: _kFails, value: '0');
      return (ok: true, left: maxFails);
    }
    final f = (int.tryParse(await _s.read(key: _kFails) ?? '0') ?? 0) + 1;
    await _s.write(key: _kFails, value: '$f');
    return (ok: false, left: (maxFails - f).clamp(0, maxFails));
  }

  static String _hash(String pin, String salt) {
    List<int> d = utf8.encode('$salt:$pin');
    for (var i = 0; i < 10000; i++) {
      d = sha256.convert(d).bytes;
    }
    return base64.encode(d);
  }
}
