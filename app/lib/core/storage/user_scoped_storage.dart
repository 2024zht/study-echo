import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Account-scoped local storage & cache isolation manager (satisfies F05 & A12).
/// Every account gets a dedicated DB filename and cache directory derived from SHA-256(userId).
class UserScopedStorage {
  final Directory baseDir;

  UserScopedStorage({required this.baseDir});

  static Future<UserScopedStorage> createDefault() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(docs.path, 'studyecho'));
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return UserScopedStorage(baseDir: root);
  }

  static String accountHash(String userId) {
    final digest = sha256.convert(utf8.encode(userId)).toString();
    return digest.substring(0, 16);
  }

  String databasePathForUser(String userId) {
    final h = accountHash(userId);
    return p.join(baseDir.path, 'accounts', h, 'studyecho_$h.db');
  }

  Directory accountDir(String userId) {
    final h = accountHash(userId);
    return Directory(p.join(baseDir.path, 'accounts', h));
  }

  Directory cacheDir(String userId, {String category = 'general'}) {
    final dir = Directory(p.join(accountDir(userId).path, 'cache', category));
    return dir;
  }

  Directory assetDir(String userId, {String category = 'assets'}) {
    return Directory(p.join(accountDir(userId).path, 'files', category));
  }

  Future<File> saveLocalBytes({
    required String userId,
    required String category,
    required String filename,
    required List<int> bytes,
    bool isCache = false,
  }) async {
    final dir = isCache
        ? cacheDir(userId, category: category)
        : assetDir(userId, category: category);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeName = p.basename(filename);
    final file = File(p.join(dir.path, safeName));
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    return tmp.rename(file.path);
  }

  /// Compute local cache size (bytes) without touching persistent unsynced assets.
  Future<int> cacheSizeBytes(String userId) async {
    final root = Directory(p.join(accountDir(userId).path, 'cache'));
    if (!await root.exists()) return 0;
    int total = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  /// Clear ONLY local cache (downloaded audio/PDF previews). Cloud originals are untouched.
  Future<void> clearLocalCacheOnly(String userId) async {
    final root = Directory(p.join(accountDir(userId).path, 'cache'));
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  }

  /// Purge all private local files for a user (used on logout if synced / account deletion).
  Future<void> wipeAccountStorage(String userId) async {
    final dir = accountDir(userId);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
