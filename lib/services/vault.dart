import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../data/repository.dart';

/// Encrypts the bodies of notes in protected classes (AES-256-GCM) and asks for
/// the device lock (biometrics or PIN) before they are opened.
///
/// The key is random, created on first use and kept in the system keystore
/// (Keychain, Android Keystore), never in the database or in exports. Titles
/// are not encrypted: they are what you see on the map.
class Vault {
  Vault._();
  static final instance = Vault._();

  static const prefix = 'enc:v1:';
  // The name is the key's id in the system keystore. Never rename it: the
  // existing key (and every protected note) would be lost.
  static const _keyName = 'second_brain_note_key';
  static const _unlockFor = Duration(minutes: 2);

  final _storage = const FlutterSecureStorage();
  final _algo = AesGcm.with256bits();
  SecretKey? _key;
  DateTime? _unlockedAt;

  static bool isEncrypted(String s) => s.startsWith(prefix);

  Future<SecretKey> _loadKey() async {
    final cached = _key;
    if (cached != null) return cached;
    var b64 = await _storage.read(key: _keyName);
    if (b64 == null) {
      final fresh = await _algo.newSecretKey();
      b64 = base64Encode(await fresh.extractBytes());
      await _storage.write(key: _keyName, value: b64);
    }
    return _key = SecretKey(base64Decode(b64));
  }

  Future<String> encrypt(String plain) async {
    if (plain.isEmpty || isEncrypted(plain)) return plain;
    final box = await _algo.encrypt(utf8.encode(plain), secretKey: await _loadKey());
    return prefix + base64Encode(box.concatenation());
  }

  Future<String> decrypt(String stored) async {
    if (!isEncrypted(stored)) return stored;
    final data = base64Decode(stored.substring(prefix.length));
    final box = SecretBox.fromConcatenation(
      data,
      nonceLength: _algo.nonceLength,
      macLength: _algo.macAlgorithm.macLength,
    );
    return utf8.decode(await _algo.decrypt(box, secretKey: await _loadKey()));
  }

  /// Asks for the device lock. Stays unlocked for two minutes. Returns false if
  /// the device has no lock set or the user cancels.
  Future<bool> unlock({String reason = 'Открыть защищённую заметку'}) async {
    final at = _unlockedAt;
    if (at != null && DateTime.now().difference(at) < _unlockFor) return true;
    try {
      final auth = LocalAuthentication();
      if (!await auth.isDeviceSupported()) return false;
      final ok = await auth.authenticate(localizedReason: reason);
      if (ok) _unlockedAt = DateTime.now();
      return ok;
    } catch (_) {
      return false;
    }
  }

  void lock() => _unlockedAt = null;

  /// Encrypts the bodies of all notes of a class that were saved before the
  /// class became protected. Returns how many notes were changed.
  Future<int> encryptNotesOf(Repository repo, String classId) async {
    var changed = 0;
    for (final n in repo.notesInClass(classId)) {
      if (n.body.isEmpty || isEncrypted(n.body) || n.primaryClassId == null) continue;
      final enc = await encrypt(n.body);
      repo.saveNote(
        id: n.id,
        title: n.title,
        body: enc,
        primaryClassId: n.primaryClassId!,
        extraClassIds: [for (final c in n.classIds) if (c != n.primaryClassId) c],
        eventAt: n.eventAt,
        repeat: n.repeat,
        leadMinutes: n.leadMinutes,
        keywords: n.keywords,
        updatedAt: n.updatedAt,
      );
      changed++;
    }
    return changed;
  }

  /// Opposite of [encryptNotesOf], for when protection is removed from a class.
  /// Notes that are still protected through another class stay encrypted.
  /// Needs the unlock first. Returns how many notes were changed.
  Future<int> decryptNotesOf(Repository repo, String classId) async {
    if (!await unlock(reason: 'Снять защиту с класса')) return -1;
    var changed = 0;
    for (final n in repo.notesInClass(classId)) {
      if (!isEncrypted(n.body) || n.primaryClassId == null) continue;
      if (repo.requiresEncryption(n.classIds)) continue;
      final plain = await decrypt(n.body);
      repo.saveNote(
        id: n.id,
        title: n.title,
        body: plain,
        primaryClassId: n.primaryClassId!,
        extraClassIds: [for (final c in n.classIds) if (c != n.primaryClassId) c],
        eventAt: n.eventAt,
        repeat: n.repeat,
        leadMinutes: n.leadMinutes,
        keywords: n.keywords,
        updatedAt: n.updatedAt,
      );
      changed++;
    }
    return changed;
  }
}
