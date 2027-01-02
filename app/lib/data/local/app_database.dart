import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'app_database.g.dart';

class LocalStudyItems extends Table {
  TextColumn get id => text()();
  TextColumn get itemType => text().withDefault(const Constant('question'))();
  TextColumn get title => text().nullable()();
  TextColumn get stem => text()();
  TextColumn get optionsJson => text().withDefault(const Constant('[]'))();
  TextColumn get questionType => text().nullable()();
  TextColumn get confirmedAnswer => text().nullable()();
  TextColumn get aiSuggestedAnswer => text().nullable()();
  TextColumn get explanation => text().nullable()();
  TextColumn get personalNote => text().nullable()();
  BoolColumn get needsVisual => boolean().withDefault(const Constant(false))();
  TextColumn get spokenScriptOverride => text().nullable()();
  BoolColumn get isDisputed => boolean().withDefault(const Constant(false))();
  TextColumn get subject => text().nullable()();
  TextColumn get reviewState => text().withDefault(const Constant('ready'))();
  TextColumn get sourceStatus => text().withDefault(const Constant('manual'))();
  IntColumn get contentVersion => integer().withDefault(const Constant(1))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class PendingMutations extends Table {
  TextColumn get mutationId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text().withDefault(const Constant('upsert'))();
  IntColumn get baseVersion => integer().nullable()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {mutationId};
}

class LocalSyncConflicts extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get localPayloadJson => text()();
  TextColumn get serverPayloadJson => text()();
  IntColumn get serverVersion => integer()();
  TextColumn get status => text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPdfAnnotations extends Table {
  TextColumn get id => text()();
  TextColumn get textbookId => text()();
  IntColumn get pageIndex => integer()();
  TextColumn get kind => text()();
  TextColumn get normRectsJson => text().withDefault(const Constant('[]'))();
  TextColumn get inkStrokesJson => text().withDefault(const Constant('[]'))();
  TextColumn get extractedText => text().nullable()();
  TextColumn get noteText => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [
  LocalStudyItems,
  PendingMutations,
  LocalSyncConflicts,
  LocalPdfAnnotations,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  factory AppDatabase.openAtPath(String filePath) {
    final file = File(filePath);
    file.parent.createSync(recursive: true);
    return AppDatabase(NativeDatabase.createInBackground(file));
  }

  factory AppDatabase.inMemory() => AppDatabase(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  Future<List<LocalStudyItem>> getAllItems() => select(localStudyItems).get();

  Future<void> upsertItem(LocalStudyItemsCompanion entry) =>
      into(localStudyItems).insertOnConflictUpdate(entry);

  Future<void> deleteItemsByIds(List<String> ids) async {
    if (ids.isEmpty) return;
    await (delete(localStudyItems)..where((t) => t.id.isIn(ids))).go();
  }

  Future<void> deleteItemsNotIn(Set<String> keepIds) async {
    if (keepIds.isEmpty) {
      await delete(localStudyItems).go();
      return;
    }
    await (delete(localStudyItems)..where((t) => t.id.isNotIn(keepIds))).go();
  }

  Future<void> enqueueMutation(PendingMutationsCompanion entry) =>
      into(pendingMutations).insertOnConflictUpdate(entry);

  Future<List<PendingMutation>> getPendingMutations() =>
      (select(pendingMutations)..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();

  Future<void> removeMutation(String id) =>
      (delete(pendingMutations)..where((t) => t.mutationId.equals(id))).go();

  Future<List<LocalSyncConflict>> getPendingConflicts() =>
      (select(localSyncConflicts)..where((t) => t.status.equals('pending')))
          .get();

  Future<void> upsertConflict(LocalSyncConflictsCompanion entry) =>
      into(localSyncConflicts).insertOnConflictUpdate(entry);

  Future<void> markConflictResolved(String id) =>
      (update(localSyncConflicts)..where((t) => t.id.equals(id)))
          .write(const LocalSyncConflictsCompanion(status: Value('resolved')));
}
