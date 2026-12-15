import 'dart:math';

/// タスクのタイプ（仕様 §2.1。v1.6 で雑務を追加。名称は互換のため BrainType のまま）
enum BrainType {
  rightBrain, // 右脳: 創造・直感系
  leftBrain, // 左脳: 論理・事務系
  zatsumu; // 雑務: 頭をほぼ使わない用事（v1.6）

  String get label => switch (this) {
        BrainType.rightBrain => '🎨 右脳',
        BrainType.leftBrain => '🧮 左脳',
        BrainType.zatsumu => '🧹 雑務',
      };

  static BrainType fromJson(Object? v) => switch (v) {
        'rightBrain' => BrainType.rightBrain,
        'zatsumu' => BrainType.zatsumu,
        _ => BrainType.leftBrain,
      };

  String toJson() => name;
}

/// Priority 4段階（仕様 §2.1）
enum Priority {
  gekiomo(label: '🔥 激重', weight: 4),
  omoi(label: '重い', weight: 3),
  futsuu(label: '普通', weight: 2),
  karui(label: '軽い', weight: 1);

  const Priority({required this.label, required this.weight});

  final String label;
  final int weight;

  static Priority fromJson(Object? v) => Priority.values.firstWhere(
        (p) => p.name == v,
        orElse: () => Priority.futsuu,
      );

  String toJson() => name;
}

String _generateId() {
  final rand = Random();
  final hex = List.generate(8, (_) => rand.nextInt(16).toRadixString(16));
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-${hex.join()}';
}

/// タスク（仕様 §4 データモデル）。
/// v2.0: AI機能の廃止に伴い chat / suggestions / firstStep を削除。
class Task {
  Task({
    String? id,
    required this.title,
    required this.brainType,
    required this.priority,
    this.deadline,
    this.progress = 0,
    this.completedAt,
    DateTime? createdAt,
  })  : id = id ?? _generateId(),
        createdAt = createdAt ?? DateTime.now();

  final String id;
  String title;
  BrainType brainType;
  Priority priority;
  DateTime? deadline; // 日付のみ意味を持つ。null=期限なし（v1.7）
  int progress; // 進捗度 0/25/50/75/100 %（v1.4）
  DateTime? completedAt; // 完了日時（v1.6。null=未完了。完了＝完了タブへ保管）
  final DateTime createdAt;

  bool get isCompleted => completedAt != null;

  /// 進捗度の正規化（v1.4）。旧3段階(1/2/3)は 25/50/75% へ、それ以外の不正値は 0。
  static int normalizeProgress(Object? v) {
    if (v is num) {
      final i = v.toInt();
      if (const [0, 25, 50, 75, 100].contains(i)) return i;
      if (i == 1) return 25;
      if (i == 2) return 50;
      if (i == 3) return 75;
    }
    return 0;
  }

  bool get hasDeadline => deadline != null;

  /// 期限なしの daysLeft（十分大きい値 → 期限順で一番最後に並ぶ）
  static const noDeadlineDays = 99999;

  /// 期限まで残り日数（マイナス = 超過）。期限なしは [noDeadlineDays]
  int get daysLeft {
    final d = deadline;
    if (d == null) return noDeadlineDays;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(d.year, d.month, d.day);
    return due.difference(today).inDays;
  }

  static String _dateToJson(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// インポート時のマイグレーション込みで復元（仕様 §2.4:
  /// 欠けたフィールドはデフォルト値で補完する。v4以前の chat / suggestions /
  /// firstStep（AI機能、v2.0で廃止）は読み捨てる）
  factory Task.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(Object? v, DateTime fallback) {
      if (v is String) {
        final parsed = DateTime.tryParse(v);
        if (parsed != null) return parsed;
      }
      return fallback;
    }

    return Task(
      id: json['id'] is String ? json['id'] as String : null,
      title: ((json['title'] ?? '') as String).trim(),
      brainType: BrainType.fromJson(json['brainType']),
      priority: Priority.fromJson(json['priority']),
      // null=期限なし（version 4〜）。欠落・不正値は従来どおり翌日で補完
      deadline: json.containsKey('deadline') && json['deadline'] == null
          ? null
          : parseDate(
              json['deadline'], DateTime.now().add(const Duration(days: 1))),
      progress: normalizeProgress(json['progress']), // v1(進捗なし)は0で補完
      // v2以前（〜アプリv1.5）は completedAt なし → null（未完了）で補完
      completedAt: json['completedAt'] is String
          ? DateTime.tryParse(json['completedAt'] as String)
          : null,
      createdAt: parseDate(json['createdAt'], DateTime.now()),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'brainType': brainType.toJson(),
        'priority': priority.toJson(),
        'deadline': deadline == null ? null : _dateToJson(deadline!),
        'progress': progress,
        'completedAt': completedAt?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
      };
}

/// タスク画面の並び替え（仕様 §2.3 v1.7）
enum TaskSort {
  priority('Priority順'), // 軽い順（既定）
  deadline('期限順'); // 期限が近い順。期限なしは一番最後

  const TaskSort(this.label);
  final String label;

  static TaskSort fromJson(Object? v) =>
      v == 'deadline' ? TaskSort.deadline : TaskSort.priority;

  String toJson() => name;
}

/// アプリ設定（仕様 §4）。v2.0: 口調・ブリーフィング時刻を廃止し、並び替えのみ。
class AppSettings {
  AppSettings({this.taskSort = TaskSort.priority});

  TaskSort taskSort; // v1.7

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      AppSettings(taskSort: TaskSort.fromJson(json['taskSort']));

  Map<String, dynamic> toJson() => {'taskSort': taskSort.toJson()};
}
