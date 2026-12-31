import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/api_client.dart';
import 'package:studyecho_app/core/storage/user_scoped_storage.dart';
import 'package:studyecho_app/data/local/app_database.dart';
import 'package:studyecho_app/data/sync/sync_coordinator.dart';

void main() {
  test('F05 / A07: Drift outbox queues offline edits and persists/resolves conflicts',
      () async {
    final tmp = await Directory.systemTemp.createTemp('studyecho_sync_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final db = AppDatabase.inMemory();
    final coord = SyncCoordinator(apiClient: ApiClient());
    await coord.openForUser(
      userId: 'user-sync-1',
      deviceId: 'phone-test',
      storage: UserScopedStorage(baseDir: tmp),
      customDatabase: db,
    );
    addTearDown(() => coord.closeSession());

    // Offline mutation persists locally & enqueues in Outbox without network
    const item = StudyItemModel(
      id: 'item-local-1',
      itemType: 'knowledge_card',
      title: '离线笔记',
      stem: '实践是检验真理的唯一标准。',
      personalNote: '离线编辑内容',
    );
    await coord.enqueueAndSyncStudyItem(item, pushImmediately: false);

    expect(await coord.pendingOutboxCount(), 1);
    final loaded = await coord.loadLocalItems();
    expect(loaded.length, 1);
    expect(loaded.first.personalNote, '离线编辑内容');

    // Insert dual-version conflict & verify load/resolve lifecycle
    await db.upsertConflict(
      LocalSyncConflictsCompanion.insert(
        id: 'conf-1',
        entityType: 'study_item',
        entityId: 'item-local-1',
        localPayloadJson: '{"personal_note":"我的离线版"}',
        serverPayloadJson: '{"personal_note":"云端修订版"}',
        serverVersion: 2,
        status: const Value('pending'),
      ),
    );
    final conflicts = await coord.loadLocalConflicts();
    expect(conflicts.length, 1);
    expect(conflicts.first.localText, '我的离线版');
    expect(conflicts.first.serverText, '云端修订版');

    await db.markConflictResolved('conf-1');
    expect((await coord.loadLocalConflicts()).length, 0);
  });
}
