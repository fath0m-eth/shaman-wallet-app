import 'package:cake_wallet/core/secure_storage.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/encrypt.dart';
import 'package:cake_wallet/entities/secret_store_key.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional unlock password, kept next to Cake Wallet's PIN in the OS secure
/// storage and encoded the same way. The app opens with either one.
///
/// A correct password is turned into the PIN and passed to Cake's AuthViewModel,
/// so the failed-attempt lockout counts PIN and password tries together.
class ShamanUnlockSecret {
  static const _passwordKey = 'shaman_unlock_password';
  static const _modeKey = 'shaman_unlock_mode';
  static const minLength = 8;

  static SecureStorage get _storage => getIt<SecureStorage>();

  static Future<bool> hasPassword() async => (await _storage.read(key: _passwordKey))?.isNotEmpty ?? false;

  static Future<void> setPassword(String password) async {
    await _storage.write(key: _passwordKey, value: encodedPinCode(pin: password));
    await setMode('password');
  }

  static Future<void> removePassword() async {
    await _storage.delete(key: _passwordKey);
    await setMode('pin');
  }

  /// The PIN, if [password] is the saved unlock password; otherwise null.
  static Future<String?> pinFor(String password) async {
    final saved = await _storage.read(key: _passwordKey);
    if (saved == null || saved.isEmpty || decodedPinCode(pin: saved) != password) return null;
    final pin = await _storage.read(key: generateStoreKeyFor(key: SecretStoreKey.pinCodePassword));
    return pin == null ? null : decodedPinCode(pin: pin);
  }

  /// Which field the unlock screen shows first: 'pin' or 'password'.
  static Future<String> mode() async {
    final prefs = await SharedPreferences.getInstance();
    final m = prefs.getString(_modeKey);
    if (m == 'password' && await hasPassword()) return 'password';
    return 'pin';
  }

  static Future<void> setMode(String mode) async => (await SharedPreferences.getInstance()).setString(_modeKey, mode);

  /// Rough strength label for the password field.
  static (String, bool) strength(String p) {
    if (p.length < minLength) return ('Too short · at least $minLength characters', false);
    var kinds = 0;
    if (RegExp(r'[a-z]').hasMatch(p)) kinds++;
    if (RegExp(r'[A-Z]').hasMatch(p)) kinds++;
    if (RegExp(r'[0-9]').hasMatch(p)) kinds++;
    if (RegExp(r'[^a-zA-Z0-9]').hasMatch(p)) kinds++;
    if (p.length >= 14 || (p.length >= 10 && kinds >= 3)) return ('Strong', true);
    if (kinds >= 2) return ('OK · longer is better', true);
    return ('Weak · mix letters, numbers and symbols, or use a longer phrase', true);
  }
}
