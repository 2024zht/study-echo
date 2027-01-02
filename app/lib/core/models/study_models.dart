class UncertainSpanModel {
  final String field;
  final String text;
  final String reason;

  const UncertainSpanModel({
    required this.field,
    required this.text,
    required this.reason,
  });

  factory UncertainSpanModel.fromJson(Map<String, dynamic> json) =>
      UncertainSpanModel(
        field: json['field']?.toString() ?? 'stem',
        text: json['text']?.toString() ?? '',
        reason: json['reason']?.toString() ?? 'negation_word',
      );
}

class StudyItemModel {
  final String id;
  final String itemType; // knowledge_card | question
  final String? sourceAssetId;
  final String? localImagePath;
  final Map<String, dynamic>? sourceAnchor;
  final String sourceStatus; // linked | source_modified | source_deleted | manual
  final String? title;
  final String stem;
  final List<String> options;
  final String? questionType; // single | judge | short_answer
  final String? confirmedAnswer;
  final String? aiSuggestedAnswer;
  final String? explanation;
  final String? personalNote;
  final List<UncertainSpanModel> uncertainSpans;
  final bool needsVisual;
  final String? spokenScriptOverride;
  final bool isDisputed;
  final String? subject;
  final String? chapter;
  final List<String> tags;
  final String reviewState; // needs_review | ready
  final int contentVersion;
  final int version;

  const StudyItemModel({
    required this.id,
    required this.itemType,
    this.sourceAssetId,
    this.localImagePath,
    this.sourceAnchor,
    this.sourceStatus = 'manual',
    this.title,
    required this.stem,
    this.options = const [],
    this.questionType,
    this.confirmedAnswer,
    this.aiSuggestedAnswer,
    this.explanation,
    this.personalNote,
    this.uncertainSpans = const [],
    this.needsVisual = false,
    this.spokenScriptOverride,
    this.isDisputed = false,
    this.subject,
    this.chapter,
    this.tags = const [],
    this.reviewState = 'ready',
    this.contentVersion = 1,
    this.version = 1,
  });

  StudyItemModel copyWith({
    String? itemType,
    String? sourceAssetId,
    String? localImagePath,
    Map<String, dynamic>? sourceAnchor,
    String? title,
    String? stem,
    List<String>? options,
    String? questionType,
    String? confirmedAnswer,
    bool clearConfirmedAnswer = false,
    String? aiSuggestedAnswer,
    String? explanation,
    String? personalNote,
    bool? needsVisual,
    String? spokenScriptOverride,
    bool? isDisputed,
    String? subject,
    String? chapter,
    List<String>? tags,
    String? reviewState,
    int? contentVersion,
    int? version,
    String? sourceStatus,
  }) =>
      StudyItemModel(
        id: id,
        itemType: itemType ?? this.itemType,
        sourceAssetId: sourceAssetId ?? this.sourceAssetId,
        localImagePath: localImagePath ?? this.localImagePath,
        sourceAnchor: sourceAnchor ?? this.sourceAnchor,
        sourceStatus: sourceStatus ?? this.sourceStatus,
        title: title ?? this.title,
        stem: stem ?? this.stem,
        options: options ?? this.options,
        questionType: questionType ?? this.questionType,
        confirmedAnswer: clearConfirmedAnswer
            ? null
            : (confirmedAnswer ?? this.confirmedAnswer),
        aiSuggestedAnswer: aiSuggestedAnswer ?? this.aiSuggestedAnswer,
        explanation: explanation ?? this.explanation,
        personalNote: personalNote ?? this.personalNote,
        uncertainSpans: uncertainSpans,
        needsVisual: needsVisual ?? this.needsVisual,
        spokenScriptOverride: spokenScriptOverride ?? this.spokenScriptOverride,
        isDisputed: isDisputed ?? this.isDisputed,
        subject: subject ?? this.subject,
        chapter: chapter ?? this.chapter,
        tags: tags ?? this.tags,
        reviewState: reviewState ?? this.reviewState,
        contentVersion: contentVersion ?? this.contentVersion,
        version: version ?? this.version,
      );

  Map<String, dynamic> toSyncPayload() => {
        'id': id,
        'item_type': itemType,
        'source_asset_id': sourceAssetId,
        'source_anchor': sourceAnchor,
        'source_status': sourceStatus,
        'title': title,
        'stem': stem,
        'options': options,
        'question_type': questionType,
        'confirmed_answer': confirmedAnswer,
        'ai_suggested_answer': aiSuggestedAnswer,
        'explanation': explanation,
        'personal_note': personalNote,
        'needs_visual': needsVisual,
        'spoken_script_override': spokenScriptOverride,
        'is_disputed': isDisputed,
        'subject': subject,
        'chapter': chapter,
        'tags': tags,
        'review_state': reviewState,
      };

  factory StudyItemModel.fromJson(Map<String, dynamic> json) => StudyItemModel(
        id: json['id'].toString(),
        itemType: json['item_type']?.toString() ?? 'question',
        sourceAssetId: json['source_asset_id']?.toString(),
        localImagePath: json['local_image_path']?.toString(),
        sourceAnchor: json['source_anchor'] is Map<String, dynamic>
            ? json['source_anchor'] as Map<String, dynamic>
            : (json['source_anchor'] is Map
                ? Map<String, dynamic>.from(json['source_anchor'] as Map)
                : null),
        sourceStatus: json['source_status']?.toString() ?? 'manual',
        title: json['title']?.toString(),
        stem: json['stem']?.toString() ?? '',
        options: (json['options'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        questionType: json['question_type']?.toString(),
        confirmedAnswer: json['confirmed_answer']?.toString(),
        aiSuggestedAnswer: json['ai_suggested_answer']?.toString(),
        explanation: json['explanation']?.toString(),
        personalNote: json['personal_note']?.toString(),
        uncertainSpans: (json['uncertain_spans'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => UncertainSpanModel.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        needsVisual: json['needs_visual'] == true,
        spokenScriptOverride: json['spoken_script_override']?.toString(),
        isDisputed: json['is_disputed'] == true,
        subject: json['subject']?.toString(),
        chapter: json['chapter']?.toString(),
        tags: (json['tags'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        reviewState: json['review_state']?.toString() ?? 'ready',
        contentVersion: (json['content_version'] as num?)?.toInt() ?? 1,
        version: (json['version'] as num?)?.toInt() ?? 1,
      );
}

enum MasteryStatus { toCorrect, toConsolidate, mastered }

MasteryStatus parseMasteryStatus(String? raw) {
  switch (raw) {
    case 'to_consolidate':
      return MasteryStatus.toConsolidate;
    case 'mastered':
      return MasteryStatus.mastered;
    default:
      return MasteryStatus.toCorrect;
  }
}

String masteryStatusToApi(MasteryStatus s) {
  switch (s) {
    case MasteryStatus.toCorrect:
      return 'to_correct';
    case MasteryStatus.toConsolidate:
      return 'to_consolidate';
    case MasteryStatus.mastered:
      return 'mastered';
  }
}

class MistakeEntryModel {
  final String id;
  final String studyItemId;
  final MasteryStatus masteryStatus;
  final bool suggestedMastered;
  final int errorCount;
  final List<String> mistakeReasons;
  final List<String> independentCorrectDates;
  final StudyItemModel item;

  const MistakeEntryModel({
    required this.id,
    required this.studyItemId,
    required this.masteryStatus,
    this.suggestedMastered = false,
    required this.errorCount,
    this.mistakeReasons = const [],
    this.independentCorrectDates = const [],
    required this.item,
  });

  MistakeEntryModel copyWith({
    MasteryStatus? masteryStatus,
    bool? suggestedMastered,
    int? errorCount,
    List<String>? mistakeReasons,
    List<String>? independentCorrectDates,
    StudyItemModel? item,
  }) =>
      MistakeEntryModel(
        id: id,
        studyItemId: studyItemId,
        masteryStatus: masteryStatus ?? this.masteryStatus,
        suggestedMastered: suggestedMastered ?? this.suggestedMastered,
        errorCount: errorCount ?? this.errorCount,
        mistakeReasons: mistakeReasons ?? this.mistakeReasons,
        independentCorrectDates:
            independentCorrectDates ?? this.independentCorrectDates,
        item: item ?? this.item,
      );

  static String statusLabel(MasteryStatus s) {
    switch (s) {
      case MasteryStatus.toCorrect:
        return '待订正';
      case MasteryStatus.toConsolidate:
        return '待巩固';
      case MasteryStatus.mastered:
        return '已掌握';
    }
  }

  factory MistakeEntryModel.fromJson(
    Map<String, dynamic> json, {
    StudyItemModel? fallbackItem,
  }) {
    final rawItem = json['item'];
    final item = rawItem is Map
        ? StudyItemModel.fromJson(Map<String, dynamic>.from(rawItem))
        : (fallbackItem ??
            StudyItemModel(
              id: json['study_item_id'].toString(),
              itemType: 'question',
              stem: '',
            ));
    return MistakeEntryModel(
      id: json['id'].toString(),
      studyItemId: json['study_item_id'].toString(),
      masteryStatus: parseMasteryStatus(json['mastery_status']?.toString()),
      suggestedMastered: json['suggested_mastered'] == true,
      errorCount: (json['error_count'] as num?)?.toInt() ?? 0,
      mistakeReasons: (json['mistake_reasons'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      independentCorrectDates:
          (json['independent_correct_dates'] as List<dynamic>? ?? [])
              .map((e) => e.toString())
              .toList(),
      item: item,
    );
  }
}

enum PlaylistMode { verbatim, pauseQa, questionOnly }

String playlistModeToApi(PlaylistMode m) {
  switch (m) {
    case PlaylistMode.verbatim:
      return 'verbatim';
    case PlaylistMode.pauseQa:
      return 'pause_qa';
    case PlaylistMode.questionOnly:
      return 'question_only';
  }
}

class TextbookModel {
  final String id;
  final String title;
  final String? subject;
  final String? localFilePath;
  final int pageCount;
  final bool hasScannedPages;
  final String parseStatus;
  final List<Map<String, dynamic>> toc;
  final List<int> bookmarks;
  final int lastPageIndex;

  const TextbookModel({
    required this.id,
    required this.title,
    this.subject,
    this.localFilePath,
    this.pageCount = 0,
    this.hasScannedPages = false,
    this.parseStatus = 'ready',
    this.toc = const [],
    this.bookmarks = const [],
    this.lastPageIndex = 0,
  });

  TextbookModel copyWith({
    String? localFilePath,
    int? lastPageIndex,
    List<int>? bookmarks,
  }) =>
      TextbookModel(
        id: id,
        title: title,
        subject: subject,
        localFilePath: localFilePath ?? this.localFilePath,
        pageCount: pageCount,
        hasScannedPages: hasScannedPages,
        parseStatus: parseStatus,
        toc: toc,
        bookmarks: bookmarks ?? this.bookmarks,
        lastPageIndex: lastPageIndex ?? this.lastPageIndex,
      );

  factory TextbookModel.fromJson(Map<String, dynamic> json) => TextbookModel(
        id: json['id'].toString(),
        title: json['title']?.toString() ?? '未命名教材',
        subject: json['subject']?.toString(),
        pageCount: (json['page_count'] as num?)?.toInt() ?? 0,
        hasScannedPages: json['has_scanned_pages'] == true,
        parseStatus: json['parse_status']?.toString() ?? 'ready',
        toc: (json['toc'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
        bookmarks: (json['bookmarks'] as List<dynamic>? ?? [])
            .map((e) => (e as num).toInt())
            .toList(),
        lastPageIndex: (json['last_page_index'] as num?)?.toInt() ?? 0,
      );
}

class PdfAnnotationModel {
  final String id;
  final String textbookId;
  final int pageIndex;
  final String kind; // highlight | lasso | freehand_note
  final String colorHex;
  final List<List<double>> normRects;
  final List<List<List<double>>> inkStrokes;
  final String? extractedText;
  final String? noteText;

  const PdfAnnotationModel({
    required this.id,
    required this.textbookId,
    required this.pageIndex,
    required this.kind,
    this.colorHex = '#F59E0B',
    this.normRects = const [],
    this.inkStrokes = const [],
    this.extractedText,
    this.noteText,
  });

  factory PdfAnnotationModel.fromJson(Map<String, dynamic> json) {
    final rectsRaw = json['norm_rects'] as List<dynamic>? ?? [];
    final rects = rectsRaw
        .whereType<List>()
        .map((r) => r.map((n) => (n as num).toDouble()).toList())
        .toList();
    final strokesRaw = json['ink_strokes'] as List<dynamic>? ?? [];
    final strokes = strokesRaw
        .whereType<List>()
        .map((s) => s
            .whereType<List>()
            .map((pt) => pt.map((n) => (n as num).toDouble()).toList())
            .toList())
        .toList();
    return PdfAnnotationModel(
      id: json['id'].toString(),
      textbookId: json['textbook_id'].toString(),
      pageIndex: (json['page_index'] as num?)?.toInt() ?? 0,
      kind: json['kind']?.toString() ?? 'highlight',
      colorHex: json['color_hex']?.toString() ?? '#F59E0B',
      normRects: rects,
      inkStrokes: strokes,
      extractedText: json['extracted_text']?.toString(),
      noteText: json['note_text']?.toString(),
    );
  }
}

class SyncConflictModel {
  final String id;
  final String entityId;
  final String title;
  final String localText;
  final String serverText;
  final int serverVersion;

  const SyncConflictModel({
    required this.id,
    required this.entityId,
    required this.title,
    required this.localText,
    required this.serverText,
    required this.serverVersion,
  });

  factory SyncConflictModel.fromJson(Map<String, dynamic> json) {
    final local = json['local_payload'] is Map
        ? Map<String, dynamic>.from(json['local_payload'] as Map)
        : const <String, dynamic>{};
    final server = json['server_payload'] is Map
        ? Map<String, dynamic>.from(json['server_payload'] as Map)
        : const <String, dynamic>{};
    return SyncConflictModel(
      id: (json['conflict_id'] ?? json['id']).toString(),
      entityId: json['entity_id'].toString(),
      title: server['title']?.toString() ??
          local['title']?.toString() ??
          '内容冲突（${json['entity_id']}）',
      localText: (local['personal_note'] ?? local['stem'] ?? '').toString(),
      serverText: (server['personal_note'] ?? server['stem'] ?? '').toString(),
      serverVersion: (json['server_version'] as num?)?.toInt() ?? 1,
    );
  }
}
