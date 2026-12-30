// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $RemindersTable extends Reminders
    with TableInfo<$RemindersTable, ReminderRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RemindersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    additionalChecks: GeneratedColumn.checkTextLength(
      minTextLength: 1,
      maxTextLength: 50,
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _startLocalMeta = const VerificationMeta(
    'startLocal',
  );
  @override
  late final GeneratedColumn<String> startLocal = GeneratedColumn<String>(
    'start_local',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ruleJsonMeta = const VerificationMeta(
    'ruleJson',
  );
  @override
  late final GeneratedColumn<String> ruleJson = GeneratedColumn<String>(
    'rule_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _nextTriggerUtcMeta = const VerificationMeta(
    'nextTriggerUtc',
  );
  @override
  late final GeneratedColumn<int> nextTriggerUtc = GeneratedColumn<int>(
    'next_trigger_utc',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastTriggerUtcMeta = const VerificationMeta(
    'lastTriggerUtc',
  );
  @override
  late final GeneratedColumn<int> lastTriggerUtc = GeneratedColumn<int>(
    'last_trigger_utc',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    note,
    startLocal,
    ruleJson,
    enabled,
    nextTriggerUtc,
    lastTriggerUtc,
    lastError,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'reminders';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReminderRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('start_local')) {
      context.handle(
        _startLocalMeta,
        startLocal.isAcceptableOrUnknown(data['start_local']!, _startLocalMeta),
      );
    } else if (isInserting) {
      context.missing(_startLocalMeta);
    }
    if (data.containsKey('rule_json')) {
      context.handle(
        _ruleJsonMeta,
        ruleJson.isAcceptableOrUnknown(data['rule_json']!, _ruleJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_ruleJsonMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('next_trigger_utc')) {
      context.handle(
        _nextTriggerUtcMeta,
        nextTriggerUtc.isAcceptableOrUnknown(
          data['next_trigger_utc']!,
          _nextTriggerUtcMeta,
        ),
      );
    }
    if (data.containsKey('last_trigger_utc')) {
      context.handle(
        _lastTriggerUtcMeta,
        lastTriggerUtc.isAcceptableOrUnknown(
          data['last_trigger_utc']!,
          _lastTriggerUtcMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ReminderRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReminderRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      startLocal: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}start_local'],
      )!,
      ruleJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rule_json'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      nextTriggerUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}next_trigger_utc'],
      ),
      lastTriggerUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_trigger_utc'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $RemindersTable createAlias(String alias) {
    return $RemindersTable(attachedDatabase, alias);
  }
}

class ReminderRow extends DataClass implements Insertable<ReminderRow> {
  final int id;
  final String title;
  final String? note;
  final String startLocal;
  final String ruleJson;
  final bool enabled;
  final int? nextTriggerUtc;
  final int? lastTriggerUtc;
  final String? lastError;
  final int createdAt;
  final int updatedAt;
  const ReminderRow({
    required this.id,
    required this.title,
    this.note,
    required this.startLocal,
    required this.ruleJson,
    required this.enabled,
    this.nextTriggerUtc,
    this.lastTriggerUtc,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    map['start_local'] = Variable<String>(startLocal);
    map['rule_json'] = Variable<String>(ruleJson);
    map['enabled'] = Variable<bool>(enabled);
    if (!nullToAbsent || nextTriggerUtc != null) {
      map['next_trigger_utc'] = Variable<int>(nextTriggerUtc);
    }
    if (!nullToAbsent || lastTriggerUtc != null) {
      map['last_trigger_utc'] = Variable<int>(lastTriggerUtc);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  RemindersCompanion toCompanion(bool nullToAbsent) {
    return RemindersCompanion(
      id: Value(id),
      title: Value(title),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      startLocal: Value(startLocal),
      ruleJson: Value(ruleJson),
      enabled: Value(enabled),
      nextTriggerUtc: nextTriggerUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(nextTriggerUtc),
      lastTriggerUtc: lastTriggerUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(lastTriggerUtc),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory ReminderRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReminderRow(
      id: serializer.fromJson<int>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      note: serializer.fromJson<String?>(json['note']),
      startLocal: serializer.fromJson<String>(json['startLocal']),
      ruleJson: serializer.fromJson<String>(json['ruleJson']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      nextTriggerUtc: serializer.fromJson<int?>(json['nextTriggerUtc']),
      lastTriggerUtc: serializer.fromJson<int?>(json['lastTriggerUtc']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'title': serializer.toJson<String>(title),
      'note': serializer.toJson<String?>(note),
      'startLocal': serializer.toJson<String>(startLocal),
      'ruleJson': serializer.toJson<String>(ruleJson),
      'enabled': serializer.toJson<bool>(enabled),
      'nextTriggerUtc': serializer.toJson<int?>(nextTriggerUtc),
      'lastTriggerUtc': serializer.toJson<int?>(lastTriggerUtc),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  ReminderRow copyWith({
    int? id,
    String? title,
    Value<String?> note = const Value.absent(),
    String? startLocal,
    String? ruleJson,
    bool? enabled,
    Value<int?> nextTriggerUtc = const Value.absent(),
    Value<int?> lastTriggerUtc = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
    int? createdAt,
    int? updatedAt,
  }) => ReminderRow(
    id: id ?? this.id,
    title: title ?? this.title,
    note: note.present ? note.value : this.note,
    startLocal: startLocal ?? this.startLocal,
    ruleJson: ruleJson ?? this.ruleJson,
    enabled: enabled ?? this.enabled,
    nextTriggerUtc: nextTriggerUtc.present
        ? nextTriggerUtc.value
        : this.nextTriggerUtc,
    lastTriggerUtc: lastTriggerUtc.present
        ? lastTriggerUtc.value
        : this.lastTriggerUtc,
    lastError: lastError.present ? lastError.value : this.lastError,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ReminderRow copyWithCompanion(RemindersCompanion data) {
    return ReminderRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      note: data.note.present ? data.note.value : this.note,
      startLocal: data.startLocal.present
          ? data.startLocal.value
          : this.startLocal,
      ruleJson: data.ruleJson.present ? data.ruleJson.value : this.ruleJson,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      nextTriggerUtc: data.nextTriggerUtc.present
          ? data.nextTriggerUtc.value
          : this.nextTriggerUtc,
      lastTriggerUtc: data.lastTriggerUtc.present
          ? data.lastTriggerUtc.value
          : this.lastTriggerUtc,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReminderRow(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('note: $note, ')
          ..write('startLocal: $startLocal, ')
          ..write('ruleJson: $ruleJson, ')
          ..write('enabled: $enabled, ')
          ..write('nextTriggerUtc: $nextTriggerUtc, ')
          ..write('lastTriggerUtc: $lastTriggerUtc, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    note,
    startLocal,
    ruleJson,
    enabled,
    nextTriggerUtc,
    lastTriggerUtc,
    lastError,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReminderRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.note == this.note &&
          other.startLocal == this.startLocal &&
          other.ruleJson == this.ruleJson &&
          other.enabled == this.enabled &&
          other.nextTriggerUtc == this.nextTriggerUtc &&
          other.lastTriggerUtc == this.lastTriggerUtc &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class RemindersCompanion extends UpdateCompanion<ReminderRow> {
  final Value<int> id;
  final Value<String> title;
  final Value<String?> note;
  final Value<String> startLocal;
  final Value<String> ruleJson;
  final Value<bool> enabled;
  final Value<int?> nextTriggerUtc;
  final Value<int?> lastTriggerUtc;
  final Value<String?> lastError;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  const RemindersCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.note = const Value.absent(),
    this.startLocal = const Value.absent(),
    this.ruleJson = const Value.absent(),
    this.enabled = const Value.absent(),
    this.nextTriggerUtc = const Value.absent(),
    this.lastTriggerUtc = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  RemindersCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    this.note = const Value.absent(),
    required String startLocal,
    required String ruleJson,
    this.enabled = const Value.absent(),
    this.nextTriggerUtc = const Value.absent(),
    this.lastTriggerUtc = const Value.absent(),
    this.lastError = const Value.absent(),
    required int createdAt,
    required int updatedAt,
  }) : title = Value(title),
       startLocal = Value(startLocal),
       ruleJson = Value(ruleJson),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<ReminderRow> custom({
    Expression<int>? id,
    Expression<String>? title,
    Expression<String>? note,
    Expression<String>? startLocal,
    Expression<String>? ruleJson,
    Expression<bool>? enabled,
    Expression<int>? nextTriggerUtc,
    Expression<int>? lastTriggerUtc,
    Expression<String>? lastError,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (note != null) 'note': note,
      if (startLocal != null) 'start_local': startLocal,
      if (ruleJson != null) 'rule_json': ruleJson,
      if (enabled != null) 'enabled': enabled,
      if (nextTriggerUtc != null) 'next_trigger_utc': nextTriggerUtc,
      if (lastTriggerUtc != null) 'last_trigger_utc': lastTriggerUtc,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  RemindersCompanion copyWith({
    Value<int>? id,
    Value<String>? title,
    Value<String?>? note,
    Value<String>? startLocal,
    Value<String>? ruleJson,
    Value<bool>? enabled,
    Value<int?>? nextTriggerUtc,
    Value<int?>? lastTriggerUtc,
    Value<String?>? lastError,
    Value<int>? createdAt,
    Value<int>? updatedAt,
  }) {
    return RemindersCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      note: note ?? this.note,
      startLocal: startLocal ?? this.startLocal,
      ruleJson: ruleJson ?? this.ruleJson,
      enabled: enabled ?? this.enabled,
      nextTriggerUtc: nextTriggerUtc ?? this.nextTriggerUtc,
      lastTriggerUtc: lastTriggerUtc ?? this.lastTriggerUtc,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (startLocal.present) {
      map['start_local'] = Variable<String>(startLocal.value);
    }
    if (ruleJson.present) {
      map['rule_json'] = Variable<String>(ruleJson.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (nextTriggerUtc.present) {
      map['next_trigger_utc'] = Variable<int>(nextTriggerUtc.value);
    }
    if (lastTriggerUtc.present) {
      map['last_trigger_utc'] = Variable<int>(lastTriggerUtc.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RemindersCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('note: $note, ')
          ..write('startLocal: $startLocal, ')
          ..write('ruleJson: $ruleJson, ')
          ..write('enabled: $enabled, ')
          ..write('nextTriggerUtc: $nextTriggerUtc, ')
          ..write('lastTriggerUtc: $lastTriggerUtc, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $CompletionRecordsTable extends CompletionRecords
    with TableInfo<$CompletionRecordsTable, CompletionRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CompletionRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _reminderIdMeta = const VerificationMeta(
    'reminderId',
  );
  @override
  late final GeneratedColumn<int> reminderId = GeneratedColumn<int>(
    'reminder_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localDateMeta = const VerificationMeta(
    'localDate',
  );
  @override
  late final GeneratedColumn<String> localDate = GeneratedColumn<String>(
    'local_date',
    aliasedName,
    false,
    additionalChecks: GeneratedColumn.checkTextLength(
      minTextLength: 10,
      maxTextLength: 10,
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _completedAtUtcMeta = const VerificationMeta(
    'completedAtUtc',
  );
  @override
  late final GeneratedColumn<int> completedAtUtc = GeneratedColumn<int>(
    'completed_at_utc',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleSnapshotMeta = const VerificationMeta(
    'titleSnapshot',
  );
  @override
  late final GeneratedColumn<String> titleSnapshot = GeneratedColumn<String>(
    'title_snapshot',
    aliasedName,
    false,
    additionalChecks: GeneratedColumn.checkTextLength(
      minTextLength: 1,
      maxTextLength: 50,
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteSnapshotMeta = const VerificationMeta(
    'noteSnapshot',
  );
  @override
  late final GeneratedColumn<String> noteSnapshot = GeneratedColumn<String>(
    'note_snapshot',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ruleSummaryMeta = const VerificationMeta(
    'ruleSummary',
  );
  @override
  late final GeneratedColumn<String> ruleSummary = GeneratedColumn<String>(
    'rule_summary',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    reminderId,
    localDate,
    completedAtUtc,
    titleSnapshot,
    noteSnapshot,
    ruleSummary,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'completion_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<CompletionRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('reminder_id')) {
      context.handle(
        _reminderIdMeta,
        reminderId.isAcceptableOrUnknown(data['reminder_id']!, _reminderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_reminderIdMeta);
    }
    if (data.containsKey('local_date')) {
      context.handle(
        _localDateMeta,
        localDate.isAcceptableOrUnknown(data['local_date']!, _localDateMeta),
      );
    } else if (isInserting) {
      context.missing(_localDateMeta);
    }
    if (data.containsKey('completed_at_utc')) {
      context.handle(
        _completedAtUtcMeta,
        completedAtUtc.isAcceptableOrUnknown(
          data['completed_at_utc']!,
          _completedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_completedAtUtcMeta);
    }
    if (data.containsKey('title_snapshot')) {
      context.handle(
        _titleSnapshotMeta,
        titleSnapshot.isAcceptableOrUnknown(
          data['title_snapshot']!,
          _titleSnapshotMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_titleSnapshotMeta);
    }
    if (data.containsKey('note_snapshot')) {
      context.handle(
        _noteSnapshotMeta,
        noteSnapshot.isAcceptableOrUnknown(
          data['note_snapshot']!,
          _noteSnapshotMeta,
        ),
      );
    }
    if (data.containsKey('rule_summary')) {
      context.handle(
        _ruleSummaryMeta,
        ruleSummary.isAcceptableOrUnknown(
          data['rule_summary']!,
          _ruleSummaryMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CompletionRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CompletionRecordRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      reminderId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reminder_id'],
      )!,
      localDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_date'],
      )!,
      completedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completed_at_utc'],
      )!,
      titleSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_snapshot'],
      )!,
      noteSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note_snapshot'],
      ),
      ruleSummary: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rule_summary'],
      ),
    );
  }

  @override
  $CompletionRecordsTable createAlias(String alias) {
    return $CompletionRecordsTable(attachedDatabase, alias);
  }
}

class CompletionRecordRow extends DataClass
    implements Insertable<CompletionRecordRow> {
  final int id;
  final int reminderId;
  final String localDate;
  final int completedAtUtc;
  final String titleSnapshot;
  final String? noteSnapshot;
  final String? ruleSummary;
  const CompletionRecordRow({
    required this.id,
    required this.reminderId,
    required this.localDate,
    required this.completedAtUtc,
    required this.titleSnapshot,
    this.noteSnapshot,
    this.ruleSummary,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['reminder_id'] = Variable<int>(reminderId);
    map['local_date'] = Variable<String>(localDate);
    map['completed_at_utc'] = Variable<int>(completedAtUtc);
    map['title_snapshot'] = Variable<String>(titleSnapshot);
    if (!nullToAbsent || noteSnapshot != null) {
      map['note_snapshot'] = Variable<String>(noteSnapshot);
    }
    if (!nullToAbsent || ruleSummary != null) {
      map['rule_summary'] = Variable<String>(ruleSummary);
    }
    return map;
  }

  CompletionRecordsCompanion toCompanion(bool nullToAbsent) {
    return CompletionRecordsCompanion(
      id: Value(id),
      reminderId: Value(reminderId),
      localDate: Value(localDate),
      completedAtUtc: Value(completedAtUtc),
      titleSnapshot: Value(titleSnapshot),
      noteSnapshot: noteSnapshot == null && nullToAbsent
          ? const Value.absent()
          : Value(noteSnapshot),
      ruleSummary: ruleSummary == null && nullToAbsent
          ? const Value.absent()
          : Value(ruleSummary),
    );
  }

  factory CompletionRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CompletionRecordRow(
      id: serializer.fromJson<int>(json['id']),
      reminderId: serializer.fromJson<int>(json['reminderId']),
      localDate: serializer.fromJson<String>(json['localDate']),
      completedAtUtc: serializer.fromJson<int>(json['completedAtUtc']),
      titleSnapshot: serializer.fromJson<String>(json['titleSnapshot']),
      noteSnapshot: serializer.fromJson<String?>(json['noteSnapshot']),
      ruleSummary: serializer.fromJson<String?>(json['ruleSummary']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'reminderId': serializer.toJson<int>(reminderId),
      'localDate': serializer.toJson<String>(localDate),
      'completedAtUtc': serializer.toJson<int>(completedAtUtc),
      'titleSnapshot': serializer.toJson<String>(titleSnapshot),
      'noteSnapshot': serializer.toJson<String?>(noteSnapshot),
      'ruleSummary': serializer.toJson<String?>(ruleSummary),
    };
  }

  CompletionRecordRow copyWith({
    int? id,
    int? reminderId,
    String? localDate,
    int? completedAtUtc,
    String? titleSnapshot,
    Value<String?> noteSnapshot = const Value.absent(),
    Value<String?> ruleSummary = const Value.absent(),
  }) => CompletionRecordRow(
    id: id ?? this.id,
    reminderId: reminderId ?? this.reminderId,
    localDate: localDate ?? this.localDate,
    completedAtUtc: completedAtUtc ?? this.completedAtUtc,
    titleSnapshot: titleSnapshot ?? this.titleSnapshot,
    noteSnapshot: noteSnapshot.present ? noteSnapshot.value : this.noteSnapshot,
    ruleSummary: ruleSummary.present ? ruleSummary.value : this.ruleSummary,
  );
  CompletionRecordRow copyWithCompanion(CompletionRecordsCompanion data) {
    return CompletionRecordRow(
      id: data.id.present ? data.id.value : this.id,
      reminderId: data.reminderId.present
          ? data.reminderId.value
          : this.reminderId,
      localDate: data.localDate.present ? data.localDate.value : this.localDate,
      completedAtUtc: data.completedAtUtc.present
          ? data.completedAtUtc.value
          : this.completedAtUtc,
      titleSnapshot: data.titleSnapshot.present
          ? data.titleSnapshot.value
          : this.titleSnapshot,
      noteSnapshot: data.noteSnapshot.present
          ? data.noteSnapshot.value
          : this.noteSnapshot,
      ruleSummary: data.ruleSummary.present
          ? data.ruleSummary.value
          : this.ruleSummary,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CompletionRecordRow(')
          ..write('id: $id, ')
          ..write('reminderId: $reminderId, ')
          ..write('localDate: $localDate, ')
          ..write('completedAtUtc: $completedAtUtc, ')
          ..write('titleSnapshot: $titleSnapshot, ')
          ..write('noteSnapshot: $noteSnapshot, ')
          ..write('ruleSummary: $ruleSummary')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    reminderId,
    localDate,
    completedAtUtc,
    titleSnapshot,
    noteSnapshot,
    ruleSummary,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CompletionRecordRow &&
          other.id == this.id &&
          other.reminderId == this.reminderId &&
          other.localDate == this.localDate &&
          other.completedAtUtc == this.completedAtUtc &&
          other.titleSnapshot == this.titleSnapshot &&
          other.noteSnapshot == this.noteSnapshot &&
          other.ruleSummary == this.ruleSummary);
}

class CompletionRecordsCompanion extends UpdateCompanion<CompletionRecordRow> {
  final Value<int> id;
  final Value<int> reminderId;
  final Value<String> localDate;
  final Value<int> completedAtUtc;
  final Value<String> titleSnapshot;
  final Value<String?> noteSnapshot;
  final Value<String?> ruleSummary;
  const CompletionRecordsCompanion({
    this.id = const Value.absent(),
    this.reminderId = const Value.absent(),
    this.localDate = const Value.absent(),
    this.completedAtUtc = const Value.absent(),
    this.titleSnapshot = const Value.absent(),
    this.noteSnapshot = const Value.absent(),
    this.ruleSummary = const Value.absent(),
  });
  CompletionRecordsCompanion.insert({
    this.id = const Value.absent(),
    required int reminderId,
    required String localDate,
    required int completedAtUtc,
    required String titleSnapshot,
    this.noteSnapshot = const Value.absent(),
    this.ruleSummary = const Value.absent(),
  }) : reminderId = Value(reminderId),
       localDate = Value(localDate),
       completedAtUtc = Value(completedAtUtc),
       titleSnapshot = Value(titleSnapshot);
  static Insertable<CompletionRecordRow> custom({
    Expression<int>? id,
    Expression<int>? reminderId,
    Expression<String>? localDate,
    Expression<int>? completedAtUtc,
    Expression<String>? titleSnapshot,
    Expression<String>? noteSnapshot,
    Expression<String>? ruleSummary,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (reminderId != null) 'reminder_id': reminderId,
      if (localDate != null) 'local_date': localDate,
      if (completedAtUtc != null) 'completed_at_utc': completedAtUtc,
      if (titleSnapshot != null) 'title_snapshot': titleSnapshot,
      if (noteSnapshot != null) 'note_snapshot': noteSnapshot,
      if (ruleSummary != null) 'rule_summary': ruleSummary,
    });
  }

  CompletionRecordsCompanion copyWith({
    Value<int>? id,
    Value<int>? reminderId,
    Value<String>? localDate,
    Value<int>? completedAtUtc,
    Value<String>? titleSnapshot,
    Value<String?>? noteSnapshot,
    Value<String?>? ruleSummary,
  }) {
    return CompletionRecordsCompanion(
      id: id ?? this.id,
      reminderId: reminderId ?? this.reminderId,
      localDate: localDate ?? this.localDate,
      completedAtUtc: completedAtUtc ?? this.completedAtUtc,
      titleSnapshot: titleSnapshot ?? this.titleSnapshot,
      noteSnapshot: noteSnapshot ?? this.noteSnapshot,
      ruleSummary: ruleSummary ?? this.ruleSummary,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (reminderId.present) {
      map['reminder_id'] = Variable<int>(reminderId.value);
    }
    if (localDate.present) {
      map['local_date'] = Variable<String>(localDate.value);
    }
    if (completedAtUtc.present) {
      map['completed_at_utc'] = Variable<int>(completedAtUtc.value);
    }
    if (titleSnapshot.present) {
      map['title_snapshot'] = Variable<String>(titleSnapshot.value);
    }
    if (noteSnapshot.present) {
      map['note_snapshot'] = Variable<String>(noteSnapshot.value);
    }
    if (ruleSummary.present) {
      map['rule_summary'] = Variable<String>(ruleSummary.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CompletionRecordsCompanion(')
          ..write('id: $id, ')
          ..write('reminderId: $reminderId, ')
          ..write('localDate: $localDate, ')
          ..write('completedAtUtc: $completedAtUtc, ')
          ..write('titleSnapshot: $titleSnapshot, ')
          ..write('noteSnapshot: $noteSnapshot, ')
          ..write('ruleSummary: $ruleSummary')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $RemindersTable reminders = $RemindersTable(this);
  late final $CompletionRecordsTable completionRecords =
      $CompletionRecordsTable(this);
  late final Index idxRemindersEnabledNext = Index(
    'idx_reminders_enabled_next',
    'CREATE INDEX idx_reminders_enabled_next ON reminders (enabled, next_trigger_utc)',
  );
  late final Index idxCompletionReminderDateUnique = Index(
    'idx_completion_reminder_date_unique',
    'CREATE UNIQUE INDEX idx_completion_reminder_date_unique ON completion_records (reminder_id, local_date)',
  );
  late final Index idxCompletionLocalDate = Index(
    'idx_completion_local_date',
    'CREATE INDEX idx_completion_local_date ON completion_records (local_date)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    reminders,
    completionRecords,
    idxRemindersEnabledNext,
    idxCompletionReminderDateUnique,
    idxCompletionLocalDate,
  ];
}

typedef $$RemindersTableCreateCompanionBuilder = RemindersCompanion Function({
  Value<int> id,
  required String title,
  Value<String?> note,
  required String startLocal,
  required String ruleJson,
  Value<bool> enabled,
  Value<int?> nextTriggerUtc,
  Value<int?> lastTriggerUtc,
  Value<String?> lastError,
  required int createdAt,
  required int updatedAt,
});
typedef $$RemindersTableUpdateCompanionBuilder = RemindersCompanion Function({
  Value<int> id,
  Value<String> title,
  Value<String?> note,
  Value<String> startLocal,
  Value<String> ruleJson,
  Value<bool> enabled,
  Value<int?> nextTriggerUtc,
  Value<int?> lastTriggerUtc,
  Value<String?> lastError,
  Value<int> createdAt,
  Value<int> updatedAt,
});

class $$RemindersTableFilterComposer
    extends Composer<_$AppDatabase, $RemindersTable> {
  $$RemindersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get startLocal => $composableBuilder(
    column: $table.startLocal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ruleJson => $composableBuilder(
    column: $table.ruleJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get nextTriggerUtc => $composableBuilder(
    column: $table.nextTriggerUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastTriggerUtc => $composableBuilder(
    column: $table.lastTriggerUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RemindersTableOrderingComposer
    extends Composer<_$AppDatabase, $RemindersTable> {
  $$RemindersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get startLocal => $composableBuilder(
    column: $table.startLocal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ruleJson => $composableBuilder(
    column: $table.ruleJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get nextTriggerUtc => $composableBuilder(
    column: $table.nextTriggerUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastTriggerUtc => $composableBuilder(
    column: $table.lastTriggerUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RemindersTableAnnotationComposer
    extends Composer<_$AppDatabase, $RemindersTable> {
  $$RemindersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get startLocal => $composableBuilder(
    column: $table.startLocal,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ruleJson =>
      $composableBuilder(column: $table.ruleJson, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<int> get nextTriggerUtc => $composableBuilder(
    column: $table.nextTriggerUtc,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastTriggerUtc => $composableBuilder(
    column: $table.lastTriggerUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$RemindersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RemindersTable,
          ReminderRow,
          $$RemindersTableFilterComposer,
          $$RemindersTableOrderingComposer,
          $$RemindersTableAnnotationComposer,
          $$RemindersTableCreateCompanionBuilder,
          $$RemindersTableUpdateCompanionBuilder,
          (
            ReminderRow,
            BaseReferences<_$AppDatabase, $RemindersTable, ReminderRow>,
          ),
          ReminderRow,
          PrefetchHooks Function()
        > {
  $$RemindersTableTableManager(_$AppDatabase db, $RemindersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RemindersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RemindersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RemindersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String> startLocal = const Value.absent(),
                Value<String> ruleJson = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int?> nextTriggerUtc = const Value.absent(),
                Value<int?> lastTriggerUtc = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
              }) => RemindersCompanion(
                id: id,
                title: title,
                note: note,
                startLocal: startLocal,
                ruleJson: ruleJson,
                enabled: enabled,
                nextTriggerUtc: nextTriggerUtc,
                lastTriggerUtc: lastTriggerUtc,
                lastError: lastError,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String title,
                Value<String?> note = const Value.absent(),
                required String startLocal,
                required String ruleJson,
                Value<bool> enabled = const Value.absent(),
                Value<int?> nextTriggerUtc = const Value.absent(),
                Value<int?> lastTriggerUtc = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required int createdAt,
                required int updatedAt,
              }) => RemindersCompanion.insert(
                id: id,
                title: title,
                note: note,
                startLocal: startLocal,
                ruleJson: ruleJson,
                enabled: enabled,
                nextTriggerUtc: nextTriggerUtc,
                lastTriggerUtc: lastTriggerUtc,
                lastError: lastError,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RemindersTable, ReminderRow>(table),
                  BaseReferences<_$AppDatabase, $RemindersTable, ReminderRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RemindersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RemindersTable,
      ReminderRow,
      $$RemindersTableFilterComposer,
      $$RemindersTableOrderingComposer,
      $$RemindersTableAnnotationComposer,
      $$RemindersTableCreateCompanionBuilder,
      $$RemindersTableUpdateCompanionBuilder,
      (
        ReminderRow,
        BaseReferences<_$AppDatabase, $RemindersTable, ReminderRow>,
      ),
      ReminderRow,
      PrefetchHooks Function()
    >;
typedef $$CompletionRecordsTableCreateCompanionBuilder =
    CompletionRecordsCompanion Function({
      Value<int> id,
      required int reminderId,
      required String localDate,
      required int completedAtUtc,
      required String titleSnapshot,
      Value<String?> noteSnapshot,
      Value<String?> ruleSummary,
    });
typedef $$CompletionRecordsTableUpdateCompanionBuilder =
    CompletionRecordsCompanion Function({
      Value<int> id,
      Value<int> reminderId,
      Value<String> localDate,
      Value<int> completedAtUtc,
      Value<String> titleSnapshot,
      Value<String?> noteSnapshot,
      Value<String?> ruleSummary,
    });

class $$CompletionRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $CompletionRecordsTable> {
  $$CompletionRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reminderId => $composableBuilder(
    column: $table.reminderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localDate => $composableBuilder(
    column: $table.localDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completedAtUtc => $composableBuilder(
    column: $table.completedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleSnapshot => $composableBuilder(
    column: $table.titleSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get noteSnapshot => $composableBuilder(
    column: $table.noteSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ruleSummary => $composableBuilder(
    column: $table.ruleSummary,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CompletionRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $CompletionRecordsTable> {
  $$CompletionRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reminderId => $composableBuilder(
    column: $table.reminderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localDate => $composableBuilder(
    column: $table.localDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completedAtUtc => $composableBuilder(
    column: $table.completedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleSnapshot => $composableBuilder(
    column: $table.titleSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get noteSnapshot => $composableBuilder(
    column: $table.noteSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ruleSummary => $composableBuilder(
    column: $table.ruleSummary,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CompletionRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CompletionRecordsTable> {
  $$CompletionRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get reminderId => $composableBuilder(
    column: $table.reminderId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localDate =>
      $composableBuilder(column: $table.localDate, builder: (column) => column);

  GeneratedColumn<int> get completedAtUtc => $composableBuilder(
    column: $table.completedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get titleSnapshot => $composableBuilder(
    column: $table.titleSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<String> get noteSnapshot => $composableBuilder(
    column: $table.noteSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ruleSummary => $composableBuilder(
    column: $table.ruleSummary,
    builder: (column) => column,
  );
}

class $$CompletionRecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CompletionRecordsTable,
          CompletionRecordRow,
          $$CompletionRecordsTableFilterComposer,
          $$CompletionRecordsTableOrderingComposer,
          $$CompletionRecordsTableAnnotationComposer,
          $$CompletionRecordsTableCreateCompanionBuilder,
          $$CompletionRecordsTableUpdateCompanionBuilder,
          (
            CompletionRecordRow,
            BaseReferences<
              _$AppDatabase,
              $CompletionRecordsTable,
              CompletionRecordRow
            >,
          ),
          CompletionRecordRow,
          PrefetchHooks Function()
        > {
  $$CompletionRecordsTableTableManager(
    _$AppDatabase db,
    $CompletionRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CompletionRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CompletionRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CompletionRecordsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> reminderId = const Value.absent(),
                Value<String> localDate = const Value.absent(),
                Value<int> completedAtUtc = const Value.absent(),
                Value<String> titleSnapshot = const Value.absent(),
                Value<String?> noteSnapshot = const Value.absent(),
                Value<String?> ruleSummary = const Value.absent(),
              }) => CompletionRecordsCompanion(
                id: id,
                reminderId: reminderId,
                localDate: localDate,
                completedAtUtc: completedAtUtc,
                titleSnapshot: titleSnapshot,
                noteSnapshot: noteSnapshot,
                ruleSummary: ruleSummary,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int reminderId,
                required String localDate,
                required int completedAtUtc,
                required String titleSnapshot,
                Value<String?> noteSnapshot = const Value.absent(),
                Value<String?> ruleSummary = const Value.absent(),
              }) => CompletionRecordsCompanion.insert(
                id: id,
                reminderId: reminderId,
                localDate: localDate,
                completedAtUtc: completedAtUtc,
                titleSnapshot: titleSnapshot,
                noteSnapshot: noteSnapshot,
                ruleSummary: ruleSummary,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CompletionRecordsTable, CompletionRecordRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $CompletionRecordsTable,
                    CompletionRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CompletionRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CompletionRecordsTable,
      CompletionRecordRow,
      $$CompletionRecordsTableFilterComposer,
      $$CompletionRecordsTableOrderingComposer,
      $$CompletionRecordsTableAnnotationComposer,
      $$CompletionRecordsTableCreateCompanionBuilder,
      $$CompletionRecordsTableUpdateCompanionBuilder,
      (
        CompletionRecordRow,
        BaseReferences<
          _$AppDatabase,
          $CompletionRecordsTable,
          CompletionRecordRow
        >,
      ),
      CompletionRecordRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$RemindersTableTableManager get reminders =>
      $$RemindersTableTableManager(_db, _db.reminders);
  $$CompletionRecordsTableTableManager get completionRecords =>
      $$CompletionRecordsTableTableManager(_db, _db.completionRecords);
}
