// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LocalStudyItemsTable extends LocalStudyItems
    with TableInfo<$LocalStudyItemsTable, LocalStudyItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalStudyItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemTypeMeta = const VerificationMeta(
    'itemType',
  );
  @override
  late final GeneratedColumn<String> itemType = GeneratedColumn<String>(
    'item_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('question'),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stemMeta = const VerificationMeta('stem');
  @override
  late final GeneratedColumn<String> stem = GeneratedColumn<String>(
    'stem',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _optionsJsonMeta = const VerificationMeta(
    'optionsJson',
  );
  @override
  late final GeneratedColumn<String> optionsJson = GeneratedColumn<String>(
    'options_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _questionTypeMeta = const VerificationMeta(
    'questionType',
  );
  @override
  late final GeneratedColumn<String> questionType = GeneratedColumn<String>(
    'question_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _confirmedAnswerMeta = const VerificationMeta(
    'confirmedAnswer',
  );
  @override
  late final GeneratedColumn<String> confirmedAnswer = GeneratedColumn<String>(
    'confirmed_answer',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _aiSuggestedAnswerMeta = const VerificationMeta(
    'aiSuggestedAnswer',
  );
  @override
  late final GeneratedColumn<String> aiSuggestedAnswer =
      GeneratedColumn<String>(
        'ai_suggested_answer',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _explanationMeta = const VerificationMeta(
    'explanation',
  );
  @override
  late final GeneratedColumn<String> explanation = GeneratedColumn<String>(
    'explanation',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _personalNoteMeta = const VerificationMeta(
    'personalNote',
  );
  @override
  late final GeneratedColumn<String> personalNote = GeneratedColumn<String>(
    'personal_note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _needsVisualMeta = const VerificationMeta(
    'needsVisual',
  );
  @override
  late final GeneratedColumn<bool> needsVisual = GeneratedColumn<bool>(
    'needs_visual',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("needs_visual" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _spokenScriptOverrideMeta =
      const VerificationMeta('spokenScriptOverride');
  @override
  late final GeneratedColumn<String> spokenScriptOverride =
      GeneratedColumn<String>(
        'spoken_script_override',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _isDisputedMeta = const VerificationMeta(
    'isDisputed',
  );
  @override
  late final GeneratedColumn<bool> isDisputed = GeneratedColumn<bool>(
    'is_disputed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_disputed" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _subjectMeta = const VerificationMeta(
    'subject',
  );
  @override
  late final GeneratedColumn<String> subject = GeneratedColumn<String>(
    'subject',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reviewStateMeta = const VerificationMeta(
    'reviewState',
  );
  @override
  late final GeneratedColumn<String> reviewState = GeneratedColumn<String>(
    'review_state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ready'),
  );
  static const VerificationMeta _sourceStatusMeta = const VerificationMeta(
    'sourceStatus',
  );
  @override
  late final GeneratedColumn<String> sourceStatus = GeneratedColumn<String>(
    'source_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('manual'),
  );
  static const VerificationMeta _contentVersionMeta = const VerificationMeta(
    'contentVersion',
  );
  @override
  late final GeneratedColumn<int> contentVersion = GeneratedColumn<int>(
    'content_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    itemType,
    title,
    stem,
    optionsJson,
    questionType,
    confirmedAnswer,
    aiSuggestedAnswer,
    explanation,
    personalNote,
    needsVisual,
    spokenScriptOverride,
    isDisputed,
    subject,
    reviewState,
    sourceStatus,
    contentVersion,
    version,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_study_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalStudyItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('item_type')) {
      context.handle(
        _itemTypeMeta,
        itemType.isAcceptableOrUnknown(data['item_type']!, _itemTypeMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('stem')) {
      context.handle(
        _stemMeta,
        stem.isAcceptableOrUnknown(data['stem']!, _stemMeta),
      );
    } else if (isInserting) {
      context.missing(_stemMeta);
    }
    if (data.containsKey('options_json')) {
      context.handle(
        _optionsJsonMeta,
        optionsJson.isAcceptableOrUnknown(
          data['options_json']!,
          _optionsJsonMeta,
        ),
      );
    }
    if (data.containsKey('question_type')) {
      context.handle(
        _questionTypeMeta,
        questionType.isAcceptableOrUnknown(
          data['question_type']!,
          _questionTypeMeta,
        ),
      );
    }
    if (data.containsKey('confirmed_answer')) {
      context.handle(
        _confirmedAnswerMeta,
        confirmedAnswer.isAcceptableOrUnknown(
          data['confirmed_answer']!,
          _confirmedAnswerMeta,
        ),
      );
    }
    if (data.containsKey('ai_suggested_answer')) {
      context.handle(
        _aiSuggestedAnswerMeta,
        aiSuggestedAnswer.isAcceptableOrUnknown(
          data['ai_suggested_answer']!,
          _aiSuggestedAnswerMeta,
        ),
      );
    }
    if (data.containsKey('explanation')) {
      context.handle(
        _explanationMeta,
        explanation.isAcceptableOrUnknown(
          data['explanation']!,
          _explanationMeta,
        ),
      );
    }
    if (data.containsKey('personal_note')) {
      context.handle(
        _personalNoteMeta,
        personalNote.isAcceptableOrUnknown(
          data['personal_note']!,
          _personalNoteMeta,
        ),
      );
    }
    if (data.containsKey('needs_visual')) {
      context.handle(
        _needsVisualMeta,
        needsVisual.isAcceptableOrUnknown(
          data['needs_visual']!,
          _needsVisualMeta,
        ),
      );
    }
    if (data.containsKey('spoken_script_override')) {
      context.handle(
        _spokenScriptOverrideMeta,
        spokenScriptOverride.isAcceptableOrUnknown(
          data['spoken_script_override']!,
          _spokenScriptOverrideMeta,
        ),
      );
    }
    if (data.containsKey('is_disputed')) {
      context.handle(
        _isDisputedMeta,
        isDisputed.isAcceptableOrUnknown(data['is_disputed']!, _isDisputedMeta),
      );
    }
    if (data.containsKey('subject')) {
      context.handle(
        _subjectMeta,
        subject.isAcceptableOrUnknown(data['subject']!, _subjectMeta),
      );
    }
    if (data.containsKey('review_state')) {
      context.handle(
        _reviewStateMeta,
        reviewState.isAcceptableOrUnknown(
          data['review_state']!,
          _reviewStateMeta,
        ),
      );
    }
    if (data.containsKey('source_status')) {
      context.handle(
        _sourceStatusMeta,
        sourceStatus.isAcceptableOrUnknown(
          data['source_status']!,
          _sourceStatusMeta,
        ),
      );
    }
    if (data.containsKey('content_version')) {
      context.handle(
        _contentVersionMeta,
        contentVersion.isAcceptableOrUnknown(
          data['content_version']!,
          _contentVersionMeta,
        ),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalStudyItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalStudyItem(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      itemType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_type'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      stem: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}stem'],
      )!,
      optionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}options_json'],
      )!,
      questionType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}question_type'],
      ),
      confirmedAnswer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}confirmed_answer'],
      ),
      aiSuggestedAnswer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ai_suggested_answer'],
      ),
      explanation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}explanation'],
      ),
      personalNote: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}personal_note'],
      ),
      needsVisual: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}needs_visual'],
      )!,
      spokenScriptOverride: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}spoken_script_override'],
      ),
      isDisputed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_disputed'],
      )!,
      subject: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject'],
      ),
      reviewState: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}review_state'],
      )!,
      sourceStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_status'],
      )!,
      contentVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}content_version'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LocalStudyItemsTable createAlias(String alias) {
    return $LocalStudyItemsTable(attachedDatabase, alias);
  }
}

class LocalStudyItem extends DataClass implements Insertable<LocalStudyItem> {
  final String id;
  final String itemType;
  final String? title;
  final String stem;
  final String optionsJson;
  final String? questionType;
  final String? confirmedAnswer;
  final String? aiSuggestedAnswer;
  final String? explanation;
  final String? personalNote;
  final bool needsVisual;
  final String? spokenScriptOverride;
  final bool isDisputed;
  final String? subject;
  final String reviewState;
  final String sourceStatus;
  final int contentVersion;
  final int version;
  final DateTime updatedAt;
  const LocalStudyItem({
    required this.id,
    required this.itemType,
    this.title,
    required this.stem,
    required this.optionsJson,
    this.questionType,
    this.confirmedAnswer,
    this.aiSuggestedAnswer,
    this.explanation,
    this.personalNote,
    required this.needsVisual,
    this.spokenScriptOverride,
    required this.isDisputed,
    this.subject,
    required this.reviewState,
    required this.sourceStatus,
    required this.contentVersion,
    required this.version,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['item_type'] = Variable<String>(itemType);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    map['stem'] = Variable<String>(stem);
    map['options_json'] = Variable<String>(optionsJson);
    if (!nullToAbsent || questionType != null) {
      map['question_type'] = Variable<String>(questionType);
    }
    if (!nullToAbsent || confirmedAnswer != null) {
      map['confirmed_answer'] = Variable<String>(confirmedAnswer);
    }
    if (!nullToAbsent || aiSuggestedAnswer != null) {
      map['ai_suggested_answer'] = Variable<String>(aiSuggestedAnswer);
    }
    if (!nullToAbsent || explanation != null) {
      map['explanation'] = Variable<String>(explanation);
    }
    if (!nullToAbsent || personalNote != null) {
      map['personal_note'] = Variable<String>(personalNote);
    }
    map['needs_visual'] = Variable<bool>(needsVisual);
    if (!nullToAbsent || spokenScriptOverride != null) {
      map['spoken_script_override'] = Variable<String>(spokenScriptOverride);
    }
    map['is_disputed'] = Variable<bool>(isDisputed);
    if (!nullToAbsent || subject != null) {
      map['subject'] = Variable<String>(subject);
    }
    map['review_state'] = Variable<String>(reviewState);
    map['source_status'] = Variable<String>(sourceStatus);
    map['content_version'] = Variable<int>(contentVersion);
    map['version'] = Variable<int>(version);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  LocalStudyItemsCompanion toCompanion(bool nullToAbsent) {
    return LocalStudyItemsCompanion(
      id: Value(id),
      itemType: Value(itemType),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      stem: Value(stem),
      optionsJson: Value(optionsJson),
      questionType: questionType == null && nullToAbsent
          ? const Value.absent()
          : Value(questionType),
      confirmedAnswer: confirmedAnswer == null && nullToAbsent
          ? const Value.absent()
          : Value(confirmedAnswer),
      aiSuggestedAnswer: aiSuggestedAnswer == null && nullToAbsent
          ? const Value.absent()
          : Value(aiSuggestedAnswer),
      explanation: explanation == null && nullToAbsent
          ? const Value.absent()
          : Value(explanation),
      personalNote: personalNote == null && nullToAbsent
          ? const Value.absent()
          : Value(personalNote),
      needsVisual: Value(needsVisual),
      spokenScriptOverride: spokenScriptOverride == null && nullToAbsent
          ? const Value.absent()
          : Value(spokenScriptOverride),
      isDisputed: Value(isDisputed),
      subject: subject == null && nullToAbsent
          ? const Value.absent()
          : Value(subject),
      reviewState: Value(reviewState),
      sourceStatus: Value(sourceStatus),
      contentVersion: Value(contentVersion),
      version: Value(version),
      updatedAt: Value(updatedAt),
    );
  }

  factory LocalStudyItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalStudyItem(
      id: serializer.fromJson<String>(json['id']),
      itemType: serializer.fromJson<String>(json['itemType']),
      title: serializer.fromJson<String?>(json['title']),
      stem: serializer.fromJson<String>(json['stem']),
      optionsJson: serializer.fromJson<String>(json['optionsJson']),
      questionType: serializer.fromJson<String?>(json['questionType']),
      confirmedAnswer: serializer.fromJson<String?>(json['confirmedAnswer']),
      aiSuggestedAnswer: serializer.fromJson<String?>(
        json['aiSuggestedAnswer'],
      ),
      explanation: serializer.fromJson<String?>(json['explanation']),
      personalNote: serializer.fromJson<String?>(json['personalNote']),
      needsVisual: serializer.fromJson<bool>(json['needsVisual']),
      spokenScriptOverride: serializer.fromJson<String?>(
        json['spokenScriptOverride'],
      ),
      isDisputed: serializer.fromJson<bool>(json['isDisputed']),
      subject: serializer.fromJson<String?>(json['subject']),
      reviewState: serializer.fromJson<String>(json['reviewState']),
      sourceStatus: serializer.fromJson<String>(json['sourceStatus']),
      contentVersion: serializer.fromJson<int>(json['contentVersion']),
      version: serializer.fromJson<int>(json['version']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'itemType': serializer.toJson<String>(itemType),
      'title': serializer.toJson<String?>(title),
      'stem': serializer.toJson<String>(stem),
      'optionsJson': serializer.toJson<String>(optionsJson),
      'questionType': serializer.toJson<String?>(questionType),
      'confirmedAnswer': serializer.toJson<String?>(confirmedAnswer),
      'aiSuggestedAnswer': serializer.toJson<String?>(aiSuggestedAnswer),
      'explanation': serializer.toJson<String?>(explanation),
      'personalNote': serializer.toJson<String?>(personalNote),
      'needsVisual': serializer.toJson<bool>(needsVisual),
      'spokenScriptOverride': serializer.toJson<String?>(spokenScriptOverride),
      'isDisputed': serializer.toJson<bool>(isDisputed),
      'subject': serializer.toJson<String?>(subject),
      'reviewState': serializer.toJson<String>(reviewState),
      'sourceStatus': serializer.toJson<String>(sourceStatus),
      'contentVersion': serializer.toJson<int>(contentVersion),
      'version': serializer.toJson<int>(version),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  LocalStudyItem copyWith({
    String? id,
    String? itemType,
    Value<String?> title = const Value.absent(),
    String? stem,
    String? optionsJson,
    Value<String?> questionType = const Value.absent(),
    Value<String?> confirmedAnswer = const Value.absent(),
    Value<String?> aiSuggestedAnswer = const Value.absent(),
    Value<String?> explanation = const Value.absent(),
    Value<String?> personalNote = const Value.absent(),
    bool? needsVisual,
    Value<String?> spokenScriptOverride = const Value.absent(),
    bool? isDisputed,
    Value<String?> subject = const Value.absent(),
    String? reviewState,
    String? sourceStatus,
    int? contentVersion,
    int? version,
    DateTime? updatedAt,
  }) => LocalStudyItem(
    id: id ?? this.id,
    itemType: itemType ?? this.itemType,
    title: title.present ? title.value : this.title,
    stem: stem ?? this.stem,
    optionsJson: optionsJson ?? this.optionsJson,
    questionType: questionType.present ? questionType.value : this.questionType,
    confirmedAnswer: confirmedAnswer.present
        ? confirmedAnswer.value
        : this.confirmedAnswer,
    aiSuggestedAnswer: aiSuggestedAnswer.present
        ? aiSuggestedAnswer.value
        : this.aiSuggestedAnswer,
    explanation: explanation.present ? explanation.value : this.explanation,
    personalNote: personalNote.present ? personalNote.value : this.personalNote,
    needsVisual: needsVisual ?? this.needsVisual,
    spokenScriptOverride: spokenScriptOverride.present
        ? spokenScriptOverride.value
        : this.spokenScriptOverride,
    isDisputed: isDisputed ?? this.isDisputed,
    subject: subject.present ? subject.value : this.subject,
    reviewState: reviewState ?? this.reviewState,
    sourceStatus: sourceStatus ?? this.sourceStatus,
    contentVersion: contentVersion ?? this.contentVersion,
    version: version ?? this.version,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  LocalStudyItem copyWithCompanion(LocalStudyItemsCompanion data) {
    return LocalStudyItem(
      id: data.id.present ? data.id.value : this.id,
      itemType: data.itemType.present ? data.itemType.value : this.itemType,
      title: data.title.present ? data.title.value : this.title,
      stem: data.stem.present ? data.stem.value : this.stem,
      optionsJson: data.optionsJson.present
          ? data.optionsJson.value
          : this.optionsJson,
      questionType: data.questionType.present
          ? data.questionType.value
          : this.questionType,
      confirmedAnswer: data.confirmedAnswer.present
          ? data.confirmedAnswer.value
          : this.confirmedAnswer,
      aiSuggestedAnswer: data.aiSuggestedAnswer.present
          ? data.aiSuggestedAnswer.value
          : this.aiSuggestedAnswer,
      explanation: data.explanation.present
          ? data.explanation.value
          : this.explanation,
      personalNote: data.personalNote.present
          ? data.personalNote.value
          : this.personalNote,
      needsVisual: data.needsVisual.present
          ? data.needsVisual.value
          : this.needsVisual,
      spokenScriptOverride: data.spokenScriptOverride.present
          ? data.spokenScriptOverride.value
          : this.spokenScriptOverride,
      isDisputed: data.isDisputed.present
          ? data.isDisputed.value
          : this.isDisputed,
      subject: data.subject.present ? data.subject.value : this.subject,
      reviewState: data.reviewState.present
          ? data.reviewState.value
          : this.reviewState,
      sourceStatus: data.sourceStatus.present
          ? data.sourceStatus.value
          : this.sourceStatus,
      contentVersion: data.contentVersion.present
          ? data.contentVersion.value
          : this.contentVersion,
      version: data.version.present ? data.version.value : this.version,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalStudyItem(')
          ..write('id: $id, ')
          ..write('itemType: $itemType, ')
          ..write('title: $title, ')
          ..write('stem: $stem, ')
          ..write('optionsJson: $optionsJson, ')
          ..write('questionType: $questionType, ')
          ..write('confirmedAnswer: $confirmedAnswer, ')
          ..write('aiSuggestedAnswer: $aiSuggestedAnswer, ')
          ..write('explanation: $explanation, ')
          ..write('personalNote: $personalNote, ')
          ..write('needsVisual: $needsVisual, ')
          ..write('spokenScriptOverride: $spokenScriptOverride, ')
          ..write('isDisputed: $isDisputed, ')
          ..write('subject: $subject, ')
          ..write('reviewState: $reviewState, ')
          ..write('sourceStatus: $sourceStatus, ')
          ..write('contentVersion: $contentVersion, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    itemType,
    title,
    stem,
    optionsJson,
    questionType,
    confirmedAnswer,
    aiSuggestedAnswer,
    explanation,
    personalNote,
    needsVisual,
    spokenScriptOverride,
    isDisputed,
    subject,
    reviewState,
    sourceStatus,
    contentVersion,
    version,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalStudyItem &&
          other.id == this.id &&
          other.itemType == this.itemType &&
          other.title == this.title &&
          other.stem == this.stem &&
          other.optionsJson == this.optionsJson &&
          other.questionType == this.questionType &&
          other.confirmedAnswer == this.confirmedAnswer &&
          other.aiSuggestedAnswer == this.aiSuggestedAnswer &&
          other.explanation == this.explanation &&
          other.personalNote == this.personalNote &&
          other.needsVisual == this.needsVisual &&
          other.spokenScriptOverride == this.spokenScriptOverride &&
          other.isDisputed == this.isDisputed &&
          other.subject == this.subject &&
          other.reviewState == this.reviewState &&
          other.sourceStatus == this.sourceStatus &&
          other.contentVersion == this.contentVersion &&
          other.version == this.version &&
          other.updatedAt == this.updatedAt);
}

class LocalStudyItemsCompanion extends UpdateCompanion<LocalStudyItem> {
  final Value<String> id;
  final Value<String> itemType;
  final Value<String?> title;
  final Value<String> stem;
  final Value<String> optionsJson;
  final Value<String?> questionType;
  final Value<String?> confirmedAnswer;
  final Value<String?> aiSuggestedAnswer;
  final Value<String?> explanation;
  final Value<String?> personalNote;
  final Value<bool> needsVisual;
  final Value<String?> spokenScriptOverride;
  final Value<bool> isDisputed;
  final Value<String?> subject;
  final Value<String> reviewState;
  final Value<String> sourceStatus;
  final Value<int> contentVersion;
  final Value<int> version;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const LocalStudyItemsCompanion({
    this.id = const Value.absent(),
    this.itemType = const Value.absent(),
    this.title = const Value.absent(),
    this.stem = const Value.absent(),
    this.optionsJson = const Value.absent(),
    this.questionType = const Value.absent(),
    this.confirmedAnswer = const Value.absent(),
    this.aiSuggestedAnswer = const Value.absent(),
    this.explanation = const Value.absent(),
    this.personalNote = const Value.absent(),
    this.needsVisual = const Value.absent(),
    this.spokenScriptOverride = const Value.absent(),
    this.isDisputed = const Value.absent(),
    this.subject = const Value.absent(),
    this.reviewState = const Value.absent(),
    this.sourceStatus = const Value.absent(),
    this.contentVersion = const Value.absent(),
    this.version = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalStudyItemsCompanion.insert({
    required String id,
    this.itemType = const Value.absent(),
    this.title = const Value.absent(),
    required String stem,
    this.optionsJson = const Value.absent(),
    this.questionType = const Value.absent(),
    this.confirmedAnswer = const Value.absent(),
    this.aiSuggestedAnswer = const Value.absent(),
    this.explanation = const Value.absent(),
    this.personalNote = const Value.absent(),
    this.needsVisual = const Value.absent(),
    this.spokenScriptOverride = const Value.absent(),
    this.isDisputed = const Value.absent(),
    this.subject = const Value.absent(),
    this.reviewState = const Value.absent(),
    this.sourceStatus = const Value.absent(),
    this.contentVersion = const Value.absent(),
    this.version = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       stem = Value(stem);
  static Insertable<LocalStudyItem> custom({
    Expression<String>? id,
    Expression<String>? itemType,
    Expression<String>? title,
    Expression<String>? stem,
    Expression<String>? optionsJson,
    Expression<String>? questionType,
    Expression<String>? confirmedAnswer,
    Expression<String>? aiSuggestedAnswer,
    Expression<String>? explanation,
    Expression<String>? personalNote,
    Expression<bool>? needsVisual,
    Expression<String>? spokenScriptOverride,
    Expression<bool>? isDisputed,
    Expression<String>? subject,
    Expression<String>? reviewState,
    Expression<String>? sourceStatus,
    Expression<int>? contentVersion,
    Expression<int>? version,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (itemType != null) 'item_type': itemType,
      if (title != null) 'title': title,
      if (stem != null) 'stem': stem,
      if (optionsJson != null) 'options_json': optionsJson,
      if (questionType != null) 'question_type': questionType,
      if (confirmedAnswer != null) 'confirmed_answer': confirmedAnswer,
      if (aiSuggestedAnswer != null) 'ai_suggested_answer': aiSuggestedAnswer,
      if (explanation != null) 'explanation': explanation,
      if (personalNote != null) 'personal_note': personalNote,
      if (needsVisual != null) 'needs_visual': needsVisual,
      if (spokenScriptOverride != null)
        'spoken_script_override': spokenScriptOverride,
      if (isDisputed != null) 'is_disputed': isDisputed,
      if (subject != null) 'subject': subject,
      if (reviewState != null) 'review_state': reviewState,
      if (sourceStatus != null) 'source_status': sourceStatus,
      if (contentVersion != null) 'content_version': contentVersion,
      if (version != null) 'version': version,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalStudyItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? itemType,
    Value<String?>? title,
    Value<String>? stem,
    Value<String>? optionsJson,
    Value<String?>? questionType,
    Value<String?>? confirmedAnswer,
    Value<String?>? aiSuggestedAnswer,
    Value<String?>? explanation,
    Value<String?>? personalNote,
    Value<bool>? needsVisual,
    Value<String?>? spokenScriptOverride,
    Value<bool>? isDisputed,
    Value<String?>? subject,
    Value<String>? reviewState,
    Value<String>? sourceStatus,
    Value<int>? contentVersion,
    Value<int>? version,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return LocalStudyItemsCompanion(
      id: id ?? this.id,
      itemType: itemType ?? this.itemType,
      title: title ?? this.title,
      stem: stem ?? this.stem,
      optionsJson: optionsJson ?? this.optionsJson,
      questionType: questionType ?? this.questionType,
      confirmedAnswer: confirmedAnswer ?? this.confirmedAnswer,
      aiSuggestedAnswer: aiSuggestedAnswer ?? this.aiSuggestedAnswer,
      explanation: explanation ?? this.explanation,
      personalNote: personalNote ?? this.personalNote,
      needsVisual: needsVisual ?? this.needsVisual,
      spokenScriptOverride: spokenScriptOverride ?? this.spokenScriptOverride,
      isDisputed: isDisputed ?? this.isDisputed,
      subject: subject ?? this.subject,
      reviewState: reviewState ?? this.reviewState,
      sourceStatus: sourceStatus ?? this.sourceStatus,
      contentVersion: contentVersion ?? this.contentVersion,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (itemType.present) {
      map['item_type'] = Variable<String>(itemType.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (stem.present) {
      map['stem'] = Variable<String>(stem.value);
    }
    if (optionsJson.present) {
      map['options_json'] = Variable<String>(optionsJson.value);
    }
    if (questionType.present) {
      map['question_type'] = Variable<String>(questionType.value);
    }
    if (confirmedAnswer.present) {
      map['confirmed_answer'] = Variable<String>(confirmedAnswer.value);
    }
    if (aiSuggestedAnswer.present) {
      map['ai_suggested_answer'] = Variable<String>(aiSuggestedAnswer.value);
    }
    if (explanation.present) {
      map['explanation'] = Variable<String>(explanation.value);
    }
    if (personalNote.present) {
      map['personal_note'] = Variable<String>(personalNote.value);
    }
    if (needsVisual.present) {
      map['needs_visual'] = Variable<bool>(needsVisual.value);
    }
    if (spokenScriptOverride.present) {
      map['spoken_script_override'] = Variable<String>(
        spokenScriptOverride.value,
      );
    }
    if (isDisputed.present) {
      map['is_disputed'] = Variable<bool>(isDisputed.value);
    }
    if (subject.present) {
      map['subject'] = Variable<String>(subject.value);
    }
    if (reviewState.present) {
      map['review_state'] = Variable<String>(reviewState.value);
    }
    if (sourceStatus.present) {
      map['source_status'] = Variable<String>(sourceStatus.value);
    }
    if (contentVersion.present) {
      map['content_version'] = Variable<int>(contentVersion.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalStudyItemsCompanion(')
          ..write('id: $id, ')
          ..write('itemType: $itemType, ')
          ..write('title: $title, ')
          ..write('stem: $stem, ')
          ..write('optionsJson: $optionsJson, ')
          ..write('questionType: $questionType, ')
          ..write('confirmedAnswer: $confirmedAnswer, ')
          ..write('aiSuggestedAnswer: $aiSuggestedAnswer, ')
          ..write('explanation: $explanation, ')
          ..write('personalNote: $personalNote, ')
          ..write('needsVisual: $needsVisual, ')
          ..write('spokenScriptOverride: $spokenScriptOverride, ')
          ..write('isDisputed: $isDisputed, ')
          ..write('subject: $subject, ')
          ..write('reviewState: $reviewState, ')
          ..write('sourceStatus: $sourceStatus, ')
          ..write('contentVersion: $contentVersion, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PendingMutationsTable extends PendingMutations
    with TableInfo<$PendingMutationsTable, PendingMutation> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingMutationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _mutationIdMeta = const VerificationMeta(
    'mutationId',
  );
  @override
  late final GeneratedColumn<String> mutationId = GeneratedColumn<String>(
    'mutation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationMeta = const VerificationMeta(
    'operation',
  );
  @override
  late final GeneratedColumn<String> operation = GeneratedColumn<String>(
    'operation',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('upsert'),
  );
  static const VerificationMeta _baseVersionMeta = const VerificationMeta(
    'baseVersion',
  );
  @override
  late final GeneratedColumn<int> baseVersion = GeneratedColumn<int>(
    'base_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    mutationId,
    entityType,
    entityId,
    operation,
    baseVersion,
    payloadJson,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_mutations';
  @override
  VerificationContext validateIntegrity(
    Insertable<PendingMutation> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('mutation_id')) {
      context.handle(
        _mutationIdMeta,
        mutationId.isAcceptableOrUnknown(data['mutation_id']!, _mutationIdMeta),
      );
    } else if (isInserting) {
      context.missing(_mutationIdMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('operation')) {
      context.handle(
        _operationMeta,
        operation.isAcceptableOrUnknown(data['operation']!, _operationMeta),
      );
    }
    if (data.containsKey('base_version')) {
      context.handle(
        _baseVersionMeta,
        baseVersion.isAcceptableOrUnknown(
          data['base_version']!,
          _baseVersionMeta,
        ),
      );
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {mutationId};
  @override
  PendingMutation map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingMutation(
      mutationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mutation_id'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      operation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation'],
      )!,
      baseVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}base_version'],
      ),
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PendingMutationsTable createAlias(String alias) {
    return $PendingMutationsTable(attachedDatabase, alias);
  }
}

class PendingMutation extends DataClass implements Insertable<PendingMutation> {
  final String mutationId;
  final String entityType;
  final String entityId;
  final String operation;
  final int? baseVersion;
  final String payloadJson;
  final DateTime createdAt;
  const PendingMutation({
    required this.mutationId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    this.baseVersion,
    required this.payloadJson,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['mutation_id'] = Variable<String>(mutationId);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['operation'] = Variable<String>(operation);
    if (!nullToAbsent || baseVersion != null) {
      map['base_version'] = Variable<int>(baseVersion);
    }
    map['payload_json'] = Variable<String>(payloadJson);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  PendingMutationsCompanion toCompanion(bool nullToAbsent) {
    return PendingMutationsCompanion(
      mutationId: Value(mutationId),
      entityType: Value(entityType),
      entityId: Value(entityId),
      operation: Value(operation),
      baseVersion: baseVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(baseVersion),
      payloadJson: Value(payloadJson),
      createdAt: Value(createdAt),
    );
  }

  factory PendingMutation.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingMutation(
      mutationId: serializer.fromJson<String>(json['mutationId']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      operation: serializer.fromJson<String>(json['operation']),
      baseVersion: serializer.fromJson<int?>(json['baseVersion']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'mutationId': serializer.toJson<String>(mutationId),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'operation': serializer.toJson<String>(operation),
      'baseVersion': serializer.toJson<int?>(baseVersion),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  PendingMutation copyWith({
    String? mutationId,
    String? entityType,
    String? entityId,
    String? operation,
    Value<int?> baseVersion = const Value.absent(),
    String? payloadJson,
    DateTime? createdAt,
  }) => PendingMutation(
    mutationId: mutationId ?? this.mutationId,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    operation: operation ?? this.operation,
    baseVersion: baseVersion.present ? baseVersion.value : this.baseVersion,
    payloadJson: payloadJson ?? this.payloadJson,
    createdAt: createdAt ?? this.createdAt,
  );
  PendingMutation copyWithCompanion(PendingMutationsCompanion data) {
    return PendingMutation(
      mutationId: data.mutationId.present
          ? data.mutationId.value
          : this.mutationId,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      operation: data.operation.present ? data.operation.value : this.operation,
      baseVersion: data.baseVersion.present
          ? data.baseVersion.value
          : this.baseVersion,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingMutation(')
          ..write('mutationId: $mutationId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('operation: $operation, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    mutationId,
    entityType,
    entityId,
    operation,
    baseVersion,
    payloadJson,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingMutation &&
          other.mutationId == this.mutationId &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.operation == this.operation &&
          other.baseVersion == this.baseVersion &&
          other.payloadJson == this.payloadJson &&
          other.createdAt == this.createdAt);
}

class PendingMutationsCompanion extends UpdateCompanion<PendingMutation> {
  final Value<String> mutationId;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> operation;
  final Value<int?> baseVersion;
  final Value<String> payloadJson;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const PendingMutationsCompanion({
    this.mutationId = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.operation = const Value.absent(),
    this.baseVersion = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PendingMutationsCompanion.insert({
    required String mutationId,
    required String entityType,
    required String entityId,
    this.operation = const Value.absent(),
    this.baseVersion = const Value.absent(),
    required String payloadJson,
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : mutationId = Value(mutationId),
       entityType = Value(entityType),
       entityId = Value(entityId),
       payloadJson = Value(payloadJson);
  static Insertable<PendingMutation> custom({
    Expression<String>? mutationId,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? operation,
    Expression<int>? baseVersion,
    Expression<String>? payloadJson,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (mutationId != null) 'mutation_id': mutationId,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (operation != null) 'operation': operation,
      if (baseVersion != null) 'base_version': baseVersion,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PendingMutationsCompanion copyWith({
    Value<String>? mutationId,
    Value<String>? entityType,
    Value<String>? entityId,
    Value<String>? operation,
    Value<int?>? baseVersion,
    Value<String>? payloadJson,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return PendingMutationsCompanion(
      mutationId: mutationId ?? this.mutationId,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      operation: operation ?? this.operation,
      baseVersion: baseVersion ?? this.baseVersion,
      payloadJson: payloadJson ?? this.payloadJson,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (mutationId.present) {
      map['mutation_id'] = Variable<String>(mutationId.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (operation.present) {
      map['operation'] = Variable<String>(operation.value);
    }
    if (baseVersion.present) {
      map['base_version'] = Variable<int>(baseVersion.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingMutationsCompanion(')
          ..write('mutationId: $mutationId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('operation: $operation, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalSyncConflictsTable extends LocalSyncConflicts
    with TableInfo<$LocalSyncConflictsTable, LocalSyncConflict> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalSyncConflictsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localPayloadJsonMeta = const VerificationMeta(
    'localPayloadJson',
  );
  @override
  late final GeneratedColumn<String> localPayloadJson = GeneratedColumn<String>(
    'local_payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverPayloadJsonMeta = const VerificationMeta(
    'serverPayloadJson',
  );
  @override
  late final GeneratedColumn<String> serverPayloadJson =
      GeneratedColumn<String>(
        'server_payload_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _serverVersionMeta = const VerificationMeta(
    'serverVersion',
  );
  @override
  late final GeneratedColumn<int> serverVersion = GeneratedColumn<int>(
    'server_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entityType,
    entityId,
    localPayloadJson,
    serverPayloadJson,
    serverVersion,
    status,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_sync_conflicts';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalSyncConflict> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('local_payload_json')) {
      context.handle(
        _localPayloadJsonMeta,
        localPayloadJson.isAcceptableOrUnknown(
          data['local_payload_json']!,
          _localPayloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_localPayloadJsonMeta);
    }
    if (data.containsKey('server_payload_json')) {
      context.handle(
        _serverPayloadJsonMeta,
        serverPayloadJson.isAcceptableOrUnknown(
          data['server_payload_json']!,
          _serverPayloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_serverPayloadJsonMeta);
    }
    if (data.containsKey('server_version')) {
      context.handle(
        _serverVersionMeta,
        serverVersion.isAcceptableOrUnknown(
          data['server_version']!,
          _serverVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_serverVersionMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalSyncConflict map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalSyncConflict(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      localPayloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_payload_json'],
      )!,
      serverPayloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}server_payload_json'],
      )!,
      serverVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}server_version'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $LocalSyncConflictsTable createAlias(String alias) {
    return $LocalSyncConflictsTable(attachedDatabase, alias);
  }
}

class LocalSyncConflict extends DataClass
    implements Insertable<LocalSyncConflict> {
  final String id;
  final String entityType;
  final String entityId;
  final String localPayloadJson;
  final String serverPayloadJson;
  final int serverVersion;
  final String status;
  const LocalSyncConflict({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.localPayloadJson,
    required this.serverPayloadJson,
    required this.serverVersion,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['local_payload_json'] = Variable<String>(localPayloadJson);
    map['server_payload_json'] = Variable<String>(serverPayloadJson);
    map['server_version'] = Variable<int>(serverVersion);
    map['status'] = Variable<String>(status);
    return map;
  }

  LocalSyncConflictsCompanion toCompanion(bool nullToAbsent) {
    return LocalSyncConflictsCompanion(
      id: Value(id),
      entityType: Value(entityType),
      entityId: Value(entityId),
      localPayloadJson: Value(localPayloadJson),
      serverPayloadJson: Value(serverPayloadJson),
      serverVersion: Value(serverVersion),
      status: Value(status),
    );
  }

  factory LocalSyncConflict.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalSyncConflict(
      id: serializer.fromJson<String>(json['id']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      localPayloadJson: serializer.fromJson<String>(json['localPayloadJson']),
      serverPayloadJson: serializer.fromJson<String>(json['serverPayloadJson']),
      serverVersion: serializer.fromJson<int>(json['serverVersion']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'localPayloadJson': serializer.toJson<String>(localPayloadJson),
      'serverPayloadJson': serializer.toJson<String>(serverPayloadJson),
      'serverVersion': serializer.toJson<int>(serverVersion),
      'status': serializer.toJson<String>(status),
    };
  }

  LocalSyncConflict copyWith({
    String? id,
    String? entityType,
    String? entityId,
    String? localPayloadJson,
    String? serverPayloadJson,
    int? serverVersion,
    String? status,
  }) => LocalSyncConflict(
    id: id ?? this.id,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    localPayloadJson: localPayloadJson ?? this.localPayloadJson,
    serverPayloadJson: serverPayloadJson ?? this.serverPayloadJson,
    serverVersion: serverVersion ?? this.serverVersion,
    status: status ?? this.status,
  );
  LocalSyncConflict copyWithCompanion(LocalSyncConflictsCompanion data) {
    return LocalSyncConflict(
      id: data.id.present ? data.id.value : this.id,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      localPayloadJson: data.localPayloadJson.present
          ? data.localPayloadJson.value
          : this.localPayloadJson,
      serverPayloadJson: data.serverPayloadJson.present
          ? data.serverPayloadJson.value
          : this.serverPayloadJson,
      serverVersion: data.serverVersion.present
          ? data.serverVersion.value
          : this.serverVersion,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalSyncConflict(')
          ..write('id: $id, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('localPayloadJson: $localPayloadJson, ')
          ..write('serverPayloadJson: $serverPayloadJson, ')
          ..write('serverVersion: $serverVersion, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    entityType,
    entityId,
    localPayloadJson,
    serverPayloadJson,
    serverVersion,
    status,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalSyncConflict &&
          other.id == this.id &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.localPayloadJson == this.localPayloadJson &&
          other.serverPayloadJson == this.serverPayloadJson &&
          other.serverVersion == this.serverVersion &&
          other.status == this.status);
}

class LocalSyncConflictsCompanion extends UpdateCompanion<LocalSyncConflict> {
  final Value<String> id;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> localPayloadJson;
  final Value<String> serverPayloadJson;
  final Value<int> serverVersion;
  final Value<String> status;
  final Value<int> rowid;
  const LocalSyncConflictsCompanion({
    this.id = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.localPayloadJson = const Value.absent(),
    this.serverPayloadJson = const Value.absent(),
    this.serverVersion = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalSyncConflictsCompanion.insert({
    required String id,
    required String entityType,
    required String entityId,
    required String localPayloadJson,
    required String serverPayloadJson,
    required int serverVersion,
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       entityType = Value(entityType),
       entityId = Value(entityId),
       localPayloadJson = Value(localPayloadJson),
       serverPayloadJson = Value(serverPayloadJson),
       serverVersion = Value(serverVersion);
  static Insertable<LocalSyncConflict> custom({
    Expression<String>? id,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? localPayloadJson,
    Expression<String>? serverPayloadJson,
    Expression<int>? serverVersion,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (localPayloadJson != null) 'local_payload_json': localPayloadJson,
      if (serverPayloadJson != null) 'server_payload_json': serverPayloadJson,
      if (serverVersion != null) 'server_version': serverVersion,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalSyncConflictsCompanion copyWith({
    Value<String>? id,
    Value<String>? entityType,
    Value<String>? entityId,
    Value<String>? localPayloadJson,
    Value<String>? serverPayloadJson,
    Value<int>? serverVersion,
    Value<String>? status,
    Value<int>? rowid,
  }) {
    return LocalSyncConflictsCompanion(
      id: id ?? this.id,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      localPayloadJson: localPayloadJson ?? this.localPayloadJson,
      serverPayloadJson: serverPayloadJson ?? this.serverPayloadJson,
      serverVersion: serverVersion ?? this.serverVersion,
      status: status ?? this.status,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (localPayloadJson.present) {
      map['local_payload_json'] = Variable<String>(localPayloadJson.value);
    }
    if (serverPayloadJson.present) {
      map['server_payload_json'] = Variable<String>(serverPayloadJson.value);
    }
    if (serverVersion.present) {
      map['server_version'] = Variable<int>(serverVersion.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalSyncConflictsCompanion(')
          ..write('id: $id, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('localPayloadJson: $localPayloadJson, ')
          ..write('serverPayloadJson: $serverPayloadJson, ')
          ..write('serverVersion: $serverVersion, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalPdfAnnotationsTable extends LocalPdfAnnotations
    with TableInfo<$LocalPdfAnnotationsTable, LocalPdfAnnotation> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPdfAnnotationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _textbookIdMeta = const VerificationMeta(
    'textbookId',
  );
  @override
  late final GeneratedColumn<String> textbookId = GeneratedColumn<String>(
    'textbook_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageIndexMeta = const VerificationMeta(
    'pageIndex',
  );
  @override
  late final GeneratedColumn<int> pageIndex = GeneratedColumn<int>(
    'page_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _normRectsJsonMeta = const VerificationMeta(
    'normRectsJson',
  );
  @override
  late final GeneratedColumn<String> normRectsJson = GeneratedColumn<String>(
    'norm_rects_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _inkStrokesJsonMeta = const VerificationMeta(
    'inkStrokesJson',
  );
  @override
  late final GeneratedColumn<String> inkStrokesJson = GeneratedColumn<String>(
    'ink_strokes_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _extractedTextMeta = const VerificationMeta(
    'extractedText',
  );
  @override
  late final GeneratedColumn<String> extractedText = GeneratedColumn<String>(
    'extracted_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _noteTextMeta = const VerificationMeta(
    'noteText',
  );
  @override
  late final GeneratedColumn<String> noteText = GeneratedColumn<String>(
    'note_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    textbookId,
    pageIndex,
    kind,
    normRectsJson,
    inkStrokesJson,
    extractedText,
    noteText,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_pdf_annotations';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalPdfAnnotation> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('textbook_id')) {
      context.handle(
        _textbookIdMeta,
        textbookId.isAcceptableOrUnknown(data['textbook_id']!, _textbookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_textbookIdMeta);
    }
    if (data.containsKey('page_index')) {
      context.handle(
        _pageIndexMeta,
        pageIndex.isAcceptableOrUnknown(data['page_index']!, _pageIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_pageIndexMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('norm_rects_json')) {
      context.handle(
        _normRectsJsonMeta,
        normRectsJson.isAcceptableOrUnknown(
          data['norm_rects_json']!,
          _normRectsJsonMeta,
        ),
      );
    }
    if (data.containsKey('ink_strokes_json')) {
      context.handle(
        _inkStrokesJsonMeta,
        inkStrokesJson.isAcceptableOrUnknown(
          data['ink_strokes_json']!,
          _inkStrokesJsonMeta,
        ),
      );
    }
    if (data.containsKey('extracted_text')) {
      context.handle(
        _extractedTextMeta,
        extractedText.isAcceptableOrUnknown(
          data['extracted_text']!,
          _extractedTextMeta,
        ),
      );
    }
    if (data.containsKey('note_text')) {
      context.handle(
        _noteTextMeta,
        noteText.isAcceptableOrUnknown(data['note_text']!, _noteTextMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalPdfAnnotation map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPdfAnnotation(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      textbookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}textbook_id'],
      )!,
      pageIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_index'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      normRectsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}norm_rects_json'],
      )!,
      inkStrokesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ink_strokes_json'],
      )!,
      extractedText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}extracted_text'],
      ),
      noteText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note_text'],
      ),
    );
  }

  @override
  $LocalPdfAnnotationsTable createAlias(String alias) {
    return $LocalPdfAnnotationsTable(attachedDatabase, alias);
  }
}

class LocalPdfAnnotation extends DataClass
    implements Insertable<LocalPdfAnnotation> {
  final String id;
  final String textbookId;
  final int pageIndex;
  final String kind;
  final String normRectsJson;
  final String inkStrokesJson;
  final String? extractedText;
  final String? noteText;
  const LocalPdfAnnotation({
    required this.id,
    required this.textbookId,
    required this.pageIndex,
    required this.kind,
    required this.normRectsJson,
    required this.inkStrokesJson,
    this.extractedText,
    this.noteText,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['textbook_id'] = Variable<String>(textbookId);
    map['page_index'] = Variable<int>(pageIndex);
    map['kind'] = Variable<String>(kind);
    map['norm_rects_json'] = Variable<String>(normRectsJson);
    map['ink_strokes_json'] = Variable<String>(inkStrokesJson);
    if (!nullToAbsent || extractedText != null) {
      map['extracted_text'] = Variable<String>(extractedText);
    }
    if (!nullToAbsent || noteText != null) {
      map['note_text'] = Variable<String>(noteText);
    }
    return map;
  }

  LocalPdfAnnotationsCompanion toCompanion(bool nullToAbsent) {
    return LocalPdfAnnotationsCompanion(
      id: Value(id),
      textbookId: Value(textbookId),
      pageIndex: Value(pageIndex),
      kind: Value(kind),
      normRectsJson: Value(normRectsJson),
      inkStrokesJson: Value(inkStrokesJson),
      extractedText: extractedText == null && nullToAbsent
          ? const Value.absent()
          : Value(extractedText),
      noteText: noteText == null && nullToAbsent
          ? const Value.absent()
          : Value(noteText),
    );
  }

  factory LocalPdfAnnotation.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPdfAnnotation(
      id: serializer.fromJson<String>(json['id']),
      textbookId: serializer.fromJson<String>(json['textbookId']),
      pageIndex: serializer.fromJson<int>(json['pageIndex']),
      kind: serializer.fromJson<String>(json['kind']),
      normRectsJson: serializer.fromJson<String>(json['normRectsJson']),
      inkStrokesJson: serializer.fromJson<String>(json['inkStrokesJson']),
      extractedText: serializer.fromJson<String?>(json['extractedText']),
      noteText: serializer.fromJson<String?>(json['noteText']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'textbookId': serializer.toJson<String>(textbookId),
      'pageIndex': serializer.toJson<int>(pageIndex),
      'kind': serializer.toJson<String>(kind),
      'normRectsJson': serializer.toJson<String>(normRectsJson),
      'inkStrokesJson': serializer.toJson<String>(inkStrokesJson),
      'extractedText': serializer.toJson<String?>(extractedText),
      'noteText': serializer.toJson<String?>(noteText),
    };
  }

  LocalPdfAnnotation copyWith({
    String? id,
    String? textbookId,
    int? pageIndex,
    String? kind,
    String? normRectsJson,
    String? inkStrokesJson,
    Value<String?> extractedText = const Value.absent(),
    Value<String?> noteText = const Value.absent(),
  }) => LocalPdfAnnotation(
    id: id ?? this.id,
    textbookId: textbookId ?? this.textbookId,
    pageIndex: pageIndex ?? this.pageIndex,
    kind: kind ?? this.kind,
    normRectsJson: normRectsJson ?? this.normRectsJson,
    inkStrokesJson: inkStrokesJson ?? this.inkStrokesJson,
    extractedText: extractedText.present
        ? extractedText.value
        : this.extractedText,
    noteText: noteText.present ? noteText.value : this.noteText,
  );
  LocalPdfAnnotation copyWithCompanion(LocalPdfAnnotationsCompanion data) {
    return LocalPdfAnnotation(
      id: data.id.present ? data.id.value : this.id,
      textbookId: data.textbookId.present
          ? data.textbookId.value
          : this.textbookId,
      pageIndex: data.pageIndex.present ? data.pageIndex.value : this.pageIndex,
      kind: data.kind.present ? data.kind.value : this.kind,
      normRectsJson: data.normRectsJson.present
          ? data.normRectsJson.value
          : this.normRectsJson,
      inkStrokesJson: data.inkStrokesJson.present
          ? data.inkStrokesJson.value
          : this.inkStrokesJson,
      extractedText: data.extractedText.present
          ? data.extractedText.value
          : this.extractedText,
      noteText: data.noteText.present ? data.noteText.value : this.noteText,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPdfAnnotation(')
          ..write('id: $id, ')
          ..write('textbookId: $textbookId, ')
          ..write('pageIndex: $pageIndex, ')
          ..write('kind: $kind, ')
          ..write('normRectsJson: $normRectsJson, ')
          ..write('inkStrokesJson: $inkStrokesJson, ')
          ..write('extractedText: $extractedText, ')
          ..write('noteText: $noteText')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    textbookId,
    pageIndex,
    kind,
    normRectsJson,
    inkStrokesJson,
    extractedText,
    noteText,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPdfAnnotation &&
          other.id == this.id &&
          other.textbookId == this.textbookId &&
          other.pageIndex == this.pageIndex &&
          other.kind == this.kind &&
          other.normRectsJson == this.normRectsJson &&
          other.inkStrokesJson == this.inkStrokesJson &&
          other.extractedText == this.extractedText &&
          other.noteText == this.noteText);
}

class LocalPdfAnnotationsCompanion extends UpdateCompanion<LocalPdfAnnotation> {
  final Value<String> id;
  final Value<String> textbookId;
  final Value<int> pageIndex;
  final Value<String> kind;
  final Value<String> normRectsJson;
  final Value<String> inkStrokesJson;
  final Value<String?> extractedText;
  final Value<String?> noteText;
  final Value<int> rowid;
  const LocalPdfAnnotationsCompanion({
    this.id = const Value.absent(),
    this.textbookId = const Value.absent(),
    this.pageIndex = const Value.absent(),
    this.kind = const Value.absent(),
    this.normRectsJson = const Value.absent(),
    this.inkStrokesJson = const Value.absent(),
    this.extractedText = const Value.absent(),
    this.noteText = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPdfAnnotationsCompanion.insert({
    required String id,
    required String textbookId,
    required int pageIndex,
    required String kind,
    this.normRectsJson = const Value.absent(),
    this.inkStrokesJson = const Value.absent(),
    this.extractedText = const Value.absent(),
    this.noteText = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       textbookId = Value(textbookId),
       pageIndex = Value(pageIndex),
       kind = Value(kind);
  static Insertable<LocalPdfAnnotation> custom({
    Expression<String>? id,
    Expression<String>? textbookId,
    Expression<int>? pageIndex,
    Expression<String>? kind,
    Expression<String>? normRectsJson,
    Expression<String>? inkStrokesJson,
    Expression<String>? extractedText,
    Expression<String>? noteText,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (textbookId != null) 'textbook_id': textbookId,
      if (pageIndex != null) 'page_index': pageIndex,
      if (kind != null) 'kind': kind,
      if (normRectsJson != null) 'norm_rects_json': normRectsJson,
      if (inkStrokesJson != null) 'ink_strokes_json': inkStrokesJson,
      if (extractedText != null) 'extracted_text': extractedText,
      if (noteText != null) 'note_text': noteText,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPdfAnnotationsCompanion copyWith({
    Value<String>? id,
    Value<String>? textbookId,
    Value<int>? pageIndex,
    Value<String>? kind,
    Value<String>? normRectsJson,
    Value<String>? inkStrokesJson,
    Value<String?>? extractedText,
    Value<String?>? noteText,
    Value<int>? rowid,
  }) {
    return LocalPdfAnnotationsCompanion(
      id: id ?? this.id,
      textbookId: textbookId ?? this.textbookId,
      pageIndex: pageIndex ?? this.pageIndex,
      kind: kind ?? this.kind,
      normRectsJson: normRectsJson ?? this.normRectsJson,
      inkStrokesJson: inkStrokesJson ?? this.inkStrokesJson,
      extractedText: extractedText ?? this.extractedText,
      noteText: noteText ?? this.noteText,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (textbookId.present) {
      map['textbook_id'] = Variable<String>(textbookId.value);
    }
    if (pageIndex.present) {
      map['page_index'] = Variable<int>(pageIndex.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (normRectsJson.present) {
      map['norm_rects_json'] = Variable<String>(normRectsJson.value);
    }
    if (inkStrokesJson.present) {
      map['ink_strokes_json'] = Variable<String>(inkStrokesJson.value);
    }
    if (extractedText.present) {
      map['extracted_text'] = Variable<String>(extractedText.value);
    }
    if (noteText.present) {
      map['note_text'] = Variable<String>(noteText.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPdfAnnotationsCompanion(')
          ..write('id: $id, ')
          ..write('textbookId: $textbookId, ')
          ..write('pageIndex: $pageIndex, ')
          ..write('kind: $kind, ')
          ..write('normRectsJson: $normRectsJson, ')
          ..write('inkStrokesJson: $inkStrokesJson, ')
          ..write('extractedText: $extractedText, ')
          ..write('noteText: $noteText, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LocalStudyItemsTable localStudyItems = $LocalStudyItemsTable(
    this,
  );
  late final $PendingMutationsTable pendingMutations = $PendingMutationsTable(
    this,
  );
  late final $LocalSyncConflictsTable localSyncConflicts =
      $LocalSyncConflictsTable(this);
  late final $LocalPdfAnnotationsTable localPdfAnnotations =
      $LocalPdfAnnotationsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localStudyItems,
    pendingMutations,
    localSyncConflicts,
    localPdfAnnotations,
  ];
}

typedef $$LocalStudyItemsTableCreateCompanionBuilder =
    LocalStudyItemsCompanion Function({
      required String id,
      Value<String> itemType,
      Value<String?> title,
      required String stem,
      Value<String> optionsJson,
      Value<String?> questionType,
      Value<String?> confirmedAnswer,
      Value<String?> aiSuggestedAnswer,
      Value<String?> explanation,
      Value<String?> personalNote,
      Value<bool> needsVisual,
      Value<String?> spokenScriptOverride,
      Value<bool> isDisputed,
      Value<String?> subject,
      Value<String> reviewState,
      Value<String> sourceStatus,
      Value<int> contentVersion,
      Value<int> version,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });
typedef $$LocalStudyItemsTableUpdateCompanionBuilder =
    LocalStudyItemsCompanion Function({
      Value<String> id,
      Value<String> itemType,
      Value<String?> title,
      Value<String> stem,
      Value<String> optionsJson,
      Value<String?> questionType,
      Value<String?> confirmedAnswer,
      Value<String?> aiSuggestedAnswer,
      Value<String?> explanation,
      Value<String?> personalNote,
      Value<bool> needsVisual,
      Value<String?> spokenScriptOverride,
      Value<bool> isDisputed,
      Value<String?> subject,
      Value<String> reviewState,
      Value<String> sourceStatus,
      Value<int> contentVersion,
      Value<int> version,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$LocalStudyItemsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalStudyItemsTable> {
  $$LocalStudyItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemType => $composableBuilder(
    column: $table.itemType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stem => $composableBuilder(
    column: $table.stem,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get optionsJson => $composableBuilder(
    column: $table.optionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get questionType => $composableBuilder(
    column: $table.questionType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get confirmedAnswer => $composableBuilder(
    column: $table.confirmedAnswer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get aiSuggestedAnswer => $composableBuilder(
    column: $table.aiSuggestedAnswer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get explanation => $composableBuilder(
    column: $table.explanation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get personalNote => $composableBuilder(
    column: $table.personalNote,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get needsVisual => $composableBuilder(
    column: $table.needsVisual,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get spokenScriptOverride => $composableBuilder(
    column: $table.spokenScriptOverride,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDisputed => $composableBuilder(
    column: $table.isDisputed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reviewState => $composableBuilder(
    column: $table.reviewState,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceStatus => $composableBuilder(
    column: $table.sourceStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get contentVersion => $composableBuilder(
    column: $table.contentVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalStudyItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalStudyItemsTable> {
  $$LocalStudyItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemType => $composableBuilder(
    column: $table.itemType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stem => $composableBuilder(
    column: $table.stem,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get optionsJson => $composableBuilder(
    column: $table.optionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get questionType => $composableBuilder(
    column: $table.questionType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get confirmedAnswer => $composableBuilder(
    column: $table.confirmedAnswer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get aiSuggestedAnswer => $composableBuilder(
    column: $table.aiSuggestedAnswer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get explanation => $composableBuilder(
    column: $table.explanation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get personalNote => $composableBuilder(
    column: $table.personalNote,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get needsVisual => $composableBuilder(
    column: $table.needsVisual,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get spokenScriptOverride => $composableBuilder(
    column: $table.spokenScriptOverride,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDisputed => $composableBuilder(
    column: $table.isDisputed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reviewState => $composableBuilder(
    column: $table.reviewState,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceStatus => $composableBuilder(
    column: $table.sourceStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get contentVersion => $composableBuilder(
    column: $table.contentVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalStudyItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalStudyItemsTable> {
  $$LocalStudyItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get itemType =>
      $composableBuilder(column: $table.itemType, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get stem =>
      $composableBuilder(column: $table.stem, builder: (column) => column);

  GeneratedColumn<String> get optionsJson => $composableBuilder(
    column: $table.optionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get questionType => $composableBuilder(
    column: $table.questionType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get confirmedAnswer => $composableBuilder(
    column: $table.confirmedAnswer,
    builder: (column) => column,
  );

  GeneratedColumn<String> get aiSuggestedAnswer => $composableBuilder(
    column: $table.aiSuggestedAnswer,
    builder: (column) => column,
  );

  GeneratedColumn<String> get explanation => $composableBuilder(
    column: $table.explanation,
    builder: (column) => column,
  );

  GeneratedColumn<String> get personalNote => $composableBuilder(
    column: $table.personalNote,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get needsVisual => $composableBuilder(
    column: $table.needsVisual,
    builder: (column) => column,
  );

  GeneratedColumn<String> get spokenScriptOverride => $composableBuilder(
    column: $table.spokenScriptOverride,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDisputed => $composableBuilder(
    column: $table.isDisputed,
    builder: (column) => column,
  );

  GeneratedColumn<String> get subject =>
      $composableBuilder(column: $table.subject, builder: (column) => column);

  GeneratedColumn<String> get reviewState => $composableBuilder(
    column: $table.reviewState,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceStatus => $composableBuilder(
    column: $table.sourceStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get contentVersion => $composableBuilder(
    column: $table.contentVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LocalStudyItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalStudyItemsTable,
          LocalStudyItem,
          $$LocalStudyItemsTableFilterComposer,
          $$LocalStudyItemsTableOrderingComposer,
          $$LocalStudyItemsTableAnnotationComposer,
          $$LocalStudyItemsTableCreateCompanionBuilder,
          $$LocalStudyItemsTableUpdateCompanionBuilder,
          (
            LocalStudyItem,
            BaseReferences<
              _$AppDatabase,
              $LocalStudyItemsTable,
              LocalStudyItem
            >,
          ),
          LocalStudyItem,
          PrefetchHooks Function()
        > {
  $$LocalStudyItemsTableTableManager(
    _$AppDatabase db,
    $LocalStudyItemsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalStudyItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalStudyItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalStudyItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> itemType = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<String> stem = const Value.absent(),
                Value<String> optionsJson = const Value.absent(),
                Value<String?> questionType = const Value.absent(),
                Value<String?> confirmedAnswer = const Value.absent(),
                Value<String?> aiSuggestedAnswer = const Value.absent(),
                Value<String?> explanation = const Value.absent(),
                Value<String?> personalNote = const Value.absent(),
                Value<bool> needsVisual = const Value.absent(),
                Value<String?> spokenScriptOverride = const Value.absent(),
                Value<bool> isDisputed = const Value.absent(),
                Value<String?> subject = const Value.absent(),
                Value<String> reviewState = const Value.absent(),
                Value<String> sourceStatus = const Value.absent(),
                Value<int> contentVersion = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStudyItemsCompanion(
                id: id,
                itemType: itemType,
                title: title,
                stem: stem,
                optionsJson: optionsJson,
                questionType: questionType,
                confirmedAnswer: confirmedAnswer,
                aiSuggestedAnswer: aiSuggestedAnswer,
                explanation: explanation,
                personalNote: personalNote,
                needsVisual: needsVisual,
                spokenScriptOverride: spokenScriptOverride,
                isDisputed: isDisputed,
                subject: subject,
                reviewState: reviewState,
                sourceStatus: sourceStatus,
                contentVersion: contentVersion,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String> itemType = const Value.absent(),
                Value<String?> title = const Value.absent(),
                required String stem,
                Value<String> optionsJson = const Value.absent(),
                Value<String?> questionType = const Value.absent(),
                Value<String?> confirmedAnswer = const Value.absent(),
                Value<String?> aiSuggestedAnswer = const Value.absent(),
                Value<String?> explanation = const Value.absent(),
                Value<String?> personalNote = const Value.absent(),
                Value<bool> needsVisual = const Value.absent(),
                Value<String?> spokenScriptOverride = const Value.absent(),
                Value<bool> isDisputed = const Value.absent(),
                Value<String?> subject = const Value.absent(),
                Value<String> reviewState = const Value.absent(),
                Value<String> sourceStatus = const Value.absent(),
                Value<int> contentVersion = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStudyItemsCompanion.insert(
                id: id,
                itemType: itemType,
                title: title,
                stem: stem,
                optionsJson: optionsJson,
                questionType: questionType,
                confirmedAnswer: confirmedAnswer,
                aiSuggestedAnswer: aiSuggestedAnswer,
                explanation: explanation,
                personalNote: personalNote,
                needsVisual: needsVisual,
                spokenScriptOverride: spokenScriptOverride,
                isDisputed: isDisputed,
                subject: subject,
                reviewState: reviewState,
                sourceStatus: sourceStatus,
                contentVersion: contentVersion,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalStudyItemsTable, LocalStudyItem>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalStudyItemsTable,
                    LocalStudyItem
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalStudyItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalStudyItemsTable,
      LocalStudyItem,
      $$LocalStudyItemsTableFilterComposer,
      $$LocalStudyItemsTableOrderingComposer,
      $$LocalStudyItemsTableAnnotationComposer,
      $$LocalStudyItemsTableCreateCompanionBuilder,
      $$LocalStudyItemsTableUpdateCompanionBuilder,
      (
        LocalStudyItem,
        BaseReferences<_$AppDatabase, $LocalStudyItemsTable, LocalStudyItem>,
      ),
      LocalStudyItem,
      PrefetchHooks Function()
    >;
typedef $$PendingMutationsTableCreateCompanionBuilder =
    PendingMutationsCompanion Function({
      required String mutationId,
      required String entityType,
      required String entityId,
      Value<String> operation,
      Value<int?> baseVersion,
      required String payloadJson,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });
typedef $$PendingMutationsTableUpdateCompanionBuilder =
    PendingMutationsCompanion Function({
      Value<String> mutationId,
      Value<String> entityType,
      Value<String> entityId,
      Value<String> operation,
      Value<int?> baseVersion,
      Value<String> payloadJson,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$PendingMutationsTableFilterComposer
    extends Composer<_$AppDatabase, $PendingMutationsTable> {
  $$PendingMutationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get mutationId => $composableBuilder(
    column: $table.mutationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PendingMutationsTableOrderingComposer
    extends Composer<_$AppDatabase, $PendingMutationsTable> {
  $$PendingMutationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get mutationId => $composableBuilder(
    column: $table.mutationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PendingMutationsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PendingMutationsTable> {
  $$PendingMutationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get mutationId => $composableBuilder(
    column: $table.mutationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get operation =>
      $composableBuilder(column: $table.operation, builder: (column) => column);

  GeneratedColumn<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$PendingMutationsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PendingMutationsTable,
          PendingMutation,
          $$PendingMutationsTableFilterComposer,
          $$PendingMutationsTableOrderingComposer,
          $$PendingMutationsTableAnnotationComposer,
          $$PendingMutationsTableCreateCompanionBuilder,
          $$PendingMutationsTableUpdateCompanionBuilder,
          (
            PendingMutation,
            BaseReferences<
              _$AppDatabase,
              $PendingMutationsTable,
              PendingMutation
            >,
          ),
          PendingMutation,
          PrefetchHooks Function()
        > {
  $$PendingMutationsTableTableManager(
    _$AppDatabase db,
    $PendingMutationsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PendingMutationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PendingMutationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PendingMutationsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> mutationId = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> operation = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PendingMutationsCompanion(
                mutationId: mutationId,
                entityType: entityType,
                entityId: entityId,
                operation: operation,
                baseVersion: baseVersion,
                payloadJson: payloadJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String mutationId,
                required String entityType,
                required String entityId,
                Value<String> operation = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                required String payloadJson,
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PendingMutationsCompanion.insert(
                mutationId: mutationId,
                entityType: entityType,
                entityId: entityId,
                operation: operation,
                baseVersion: baseVersion,
                payloadJson: payloadJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PendingMutationsTable, PendingMutation>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PendingMutationsTable,
                    PendingMutation
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PendingMutationsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PendingMutationsTable,
      PendingMutation,
      $$PendingMutationsTableFilterComposer,
      $$PendingMutationsTableOrderingComposer,
      $$PendingMutationsTableAnnotationComposer,
      $$PendingMutationsTableCreateCompanionBuilder,
      $$PendingMutationsTableUpdateCompanionBuilder,
      (
        PendingMutation,
        BaseReferences<_$AppDatabase, $PendingMutationsTable, PendingMutation>,
      ),
      PendingMutation,
      PrefetchHooks Function()
    >;
typedef $$LocalSyncConflictsTableCreateCompanionBuilder =
    LocalSyncConflictsCompanion Function({
      required String id,
      required String entityType,
      required String entityId,
      required String localPayloadJson,
      required String serverPayloadJson,
      required int serverVersion,
      Value<String> status,
      Value<int> rowid,
    });
typedef $$LocalSyncConflictsTableUpdateCompanionBuilder =
    LocalSyncConflictsCompanion Function({
      Value<String> id,
      Value<String> entityType,
      Value<String> entityId,
      Value<String> localPayloadJson,
      Value<String> serverPayloadJson,
      Value<int> serverVersion,
      Value<String> status,
      Value<int> rowid,
    });

class $$LocalSyncConflictsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalSyncConflictsTable> {
  $$LocalSyncConflictsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localPayloadJson => $composableBuilder(
    column: $table.localPayloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get serverPayloadJson => $composableBuilder(
    column: $table.serverPayloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalSyncConflictsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalSyncConflictsTable> {
  $$LocalSyncConflictsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localPayloadJson => $composableBuilder(
    column: $table.localPayloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get serverPayloadJson => $composableBuilder(
    column: $table.serverPayloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalSyncConflictsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalSyncConflictsTable> {
  $$LocalSyncConflictsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get localPayloadJson => $composableBuilder(
    column: $table.localPayloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get serverPayloadJson => $composableBuilder(
    column: $table.serverPayloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);
}

class $$LocalSyncConflictsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalSyncConflictsTable,
          LocalSyncConflict,
          $$LocalSyncConflictsTableFilterComposer,
          $$LocalSyncConflictsTableOrderingComposer,
          $$LocalSyncConflictsTableAnnotationComposer,
          $$LocalSyncConflictsTableCreateCompanionBuilder,
          $$LocalSyncConflictsTableUpdateCompanionBuilder,
          (
            LocalSyncConflict,
            BaseReferences<
              _$AppDatabase,
              $LocalSyncConflictsTable,
              LocalSyncConflict
            >,
          ),
          LocalSyncConflict,
          PrefetchHooks Function()
        > {
  $$LocalSyncConflictsTableTableManager(
    _$AppDatabase db,
    $LocalSyncConflictsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalSyncConflictsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalSyncConflictsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalSyncConflictsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> localPayloadJson = const Value.absent(),
                Value<String> serverPayloadJson = const Value.absent(),
                Value<int> serverVersion = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSyncConflictsCompanion(
                id: id,
                entityType: entityType,
                entityId: entityId,
                localPayloadJson: localPayloadJson,
                serverPayloadJson: serverPayloadJson,
                serverVersion: serverVersion,
                status: status,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String entityType,
                required String entityId,
                required String localPayloadJson,
                required String serverPayloadJson,
                required int serverVersion,
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSyncConflictsCompanion.insert(
                id: id,
                entityType: entityType,
                entityId: entityId,
                localPayloadJson: localPayloadJson,
                serverPayloadJson: serverPayloadJson,
                serverVersion: serverVersion,
                status: status,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalSyncConflictsTable, LocalSyncConflict>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalSyncConflictsTable,
                    LocalSyncConflict
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalSyncConflictsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalSyncConflictsTable,
      LocalSyncConflict,
      $$LocalSyncConflictsTableFilterComposer,
      $$LocalSyncConflictsTableOrderingComposer,
      $$LocalSyncConflictsTableAnnotationComposer,
      $$LocalSyncConflictsTableCreateCompanionBuilder,
      $$LocalSyncConflictsTableUpdateCompanionBuilder,
      (
        LocalSyncConflict,
        BaseReferences<
          _$AppDatabase,
          $LocalSyncConflictsTable,
          LocalSyncConflict
        >,
      ),
      LocalSyncConflict,
      PrefetchHooks Function()
    >;
typedef $$LocalPdfAnnotationsTableCreateCompanionBuilder =
    LocalPdfAnnotationsCompanion Function({
      required String id,
      required String textbookId,
      required int pageIndex,
      required String kind,
      Value<String> normRectsJson,
      Value<String> inkStrokesJson,
      Value<String?> extractedText,
      Value<String?> noteText,
      Value<int> rowid,
    });
typedef $$LocalPdfAnnotationsTableUpdateCompanionBuilder =
    LocalPdfAnnotationsCompanion Function({
      Value<String> id,
      Value<String> textbookId,
      Value<int> pageIndex,
      Value<String> kind,
      Value<String> normRectsJson,
      Value<String> inkStrokesJson,
      Value<String?> extractedText,
      Value<String?> noteText,
      Value<int> rowid,
    });

class $$LocalPdfAnnotationsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalPdfAnnotationsTable> {
  $$LocalPdfAnnotationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get textbookId => $composableBuilder(
    column: $table.textbookId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageIndex => $composableBuilder(
    column: $table.pageIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get normRectsJson => $composableBuilder(
    column: $table.normRectsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get inkStrokesJson => $composableBuilder(
    column: $table.inkStrokesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get extractedText => $composableBuilder(
    column: $table.extractedText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get noteText => $composableBuilder(
    column: $table.noteText,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalPdfAnnotationsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalPdfAnnotationsTable> {
  $$LocalPdfAnnotationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get textbookId => $composableBuilder(
    column: $table.textbookId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageIndex => $composableBuilder(
    column: $table.pageIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get normRectsJson => $composableBuilder(
    column: $table.normRectsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get inkStrokesJson => $composableBuilder(
    column: $table.inkStrokesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get extractedText => $composableBuilder(
    column: $table.extractedText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get noteText => $composableBuilder(
    column: $table.noteText,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalPdfAnnotationsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalPdfAnnotationsTable> {
  $$LocalPdfAnnotationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get textbookId => $composableBuilder(
    column: $table.textbookId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get pageIndex =>
      $composableBuilder(column: $table.pageIndex, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get normRectsJson => $composableBuilder(
    column: $table.normRectsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get inkStrokesJson => $composableBuilder(
    column: $table.inkStrokesJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get extractedText => $composableBuilder(
    column: $table.extractedText,
    builder: (column) => column,
  );

  GeneratedColumn<String> get noteText =>
      $composableBuilder(column: $table.noteText, builder: (column) => column);
}

class $$LocalPdfAnnotationsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalPdfAnnotationsTable,
          LocalPdfAnnotation,
          $$LocalPdfAnnotationsTableFilterComposer,
          $$LocalPdfAnnotationsTableOrderingComposer,
          $$LocalPdfAnnotationsTableAnnotationComposer,
          $$LocalPdfAnnotationsTableCreateCompanionBuilder,
          $$LocalPdfAnnotationsTableUpdateCompanionBuilder,
          (
            LocalPdfAnnotation,
            BaseReferences<
              _$AppDatabase,
              $LocalPdfAnnotationsTable,
              LocalPdfAnnotation
            >,
          ),
          LocalPdfAnnotation,
          PrefetchHooks Function()
        > {
  $$LocalPdfAnnotationsTableTableManager(
    _$AppDatabase db,
    $LocalPdfAnnotationsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPdfAnnotationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalPdfAnnotationsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalPdfAnnotationsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> textbookId = const Value.absent(),
                Value<int> pageIndex = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> normRectsJson = const Value.absent(),
                Value<String> inkStrokesJson = const Value.absent(),
                Value<String?> extractedText = const Value.absent(),
                Value<String?> noteText = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPdfAnnotationsCompanion(
                id: id,
                textbookId: textbookId,
                pageIndex: pageIndex,
                kind: kind,
                normRectsJson: normRectsJson,
                inkStrokesJson: inkStrokesJson,
                extractedText: extractedText,
                noteText: noteText,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String textbookId,
                required int pageIndex,
                required String kind,
                Value<String> normRectsJson = const Value.absent(),
                Value<String> inkStrokesJson = const Value.absent(),
                Value<String?> extractedText = const Value.absent(),
                Value<String?> noteText = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPdfAnnotationsCompanion.insert(
                id: id,
                textbookId: textbookId,
                pageIndex: pageIndex,
                kind: kind,
                normRectsJson: normRectsJson,
                inkStrokesJson: inkStrokesJson,
                extractedText: extractedText,
                noteText: noteText,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalPdfAnnotationsTable, LocalPdfAnnotation>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalPdfAnnotationsTable,
                    LocalPdfAnnotation
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPdfAnnotationsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalPdfAnnotationsTable,
      LocalPdfAnnotation,
      $$LocalPdfAnnotationsTableFilterComposer,
      $$LocalPdfAnnotationsTableOrderingComposer,
      $$LocalPdfAnnotationsTableAnnotationComposer,
      $$LocalPdfAnnotationsTableCreateCompanionBuilder,
      $$LocalPdfAnnotationsTableUpdateCompanionBuilder,
      (
        LocalPdfAnnotation,
        BaseReferences<
          _$AppDatabase,
          $LocalPdfAnnotationsTable,
          LocalPdfAnnotation
        >,
      ),
      LocalPdfAnnotation,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LocalStudyItemsTableTableManager get localStudyItems =>
      $$LocalStudyItemsTableTableManager(_db, _db.localStudyItems);
  $$PendingMutationsTableTableManager get pendingMutations =>
      $$PendingMutationsTableTableManager(_db, _db.pendingMutations);
  $$LocalSyncConflictsTableTableManager get localSyncConflicts =>
      $$LocalSyncConflictsTableTableManager(_db, _db.localSyncConflicts);
  $$LocalPdfAnnotationsTableTableManager get localPdfAnnotations =>
      $$LocalPdfAnnotationsTableTableManager(_db, _db.localPdfAnnotations);
}
