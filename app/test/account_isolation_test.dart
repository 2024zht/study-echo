import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/core/storage/user_scoped_storage.dart';

void main() {
  test('A12: accounts have isolated db paths and cache dirs; clearLocalCacheOnly preserves originals',
      () async {
    final tmp = await Directory.systemTemp.createTemp('studyecho_iso_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final storage = UserScopedStorage(baseDir: tmp);
    final dbA = storage.databasePathForUser('user-a-uuid');
    final dbB = storage.databasePathForUser('user-b-uuid');
    expect(dbA, isNot(equals(dbB)));

    // Write both persistent original and downloadable cache for User A
    final origA = await storage.saveLocalBytes(
      userId: 'user-a-uuid',
      category: 'assets',
      filename: 'shot.png',
      bytes: [1, 2, 3, 4],
      isCache: false,
    );
    final cacheA = await storage.saveLocalBytes(
      userId: 'user-a-uuid',
      category: 'audio',
      filename: 'item1.wav',
      bytes: [9, 8, 7, 6, 5],
      isCache: true,
    );

    expect(await storage.cacheSizeBytes('user-a-uuid'), 5);
    expect(await storage.cacheSizeBytes('user-b-uuid'), 0);

    await storage.clearLocalCacheOnly('user-a-uuid');
    expect(await cacheA.exists(), isFalse);
    expect(await origA.exists(), isTrue);
  });
}
