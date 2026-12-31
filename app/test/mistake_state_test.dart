import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

void main() {
  test('A03: mistake entry aggregates error count, ignores skip, suggests mastery after 2 days',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(studyStoreProvider.notifier);
    final item = container.read(studyStoreProvider).items.first;
    final initialErrors = container.read(studyStoreProvider).mistakes.first.errorCount;

    // Skip must not increase error count
    notifier.recordAttemptResult(
      item: item,
      isCorrect: false,
      dateStr: '2026-12-30',
      isSkipped: true,
    );
    expect(container.read(studyStoreProvider).mistakes.first.errorCount, initialErrors);

    // Wrong increments same single entry
    notifier.recordAttemptResult(item: item, isCorrect: false, dateStr: '2026-12-30');
    expect(container.read(studyStoreProvider).mistakes.length, 1);
    expect(container.read(studyStoreProvider).mistakes.first.errorCount, initialErrors + 1);

    // Two distinct calendar dates correct -> suggestedMastered = true
    notifier.recordAttemptResult(item: item, isCorrect: true, dateStr: '2026-12-31');
    expect(container.read(studyStoreProvider).mistakes.first.suggestedMastered, isFalse);
    notifier.recordAttemptResult(item: item, isCorrect: true, dateStr: '2027-01-01');
    expect(container.read(studyStoreProvider).mistakes.first.suggestedMastered, isTrue);
  });
}
