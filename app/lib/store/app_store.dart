import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/task.dart';

/// インポート結果
sealed class ImportResult {
  const ImportResult();
}

class ImportSuccess extends ImportResult {
  const ImportSuccess(this.count);
  final int count;
}

class ImportError extends ImportResult {
  const ImportError(this.message);
  final String message;
}

/// アプリ全体の状態と永続化（ローカルのみ、仕様 §5）。
/// 保存形式はエクスポートと同じ JSON なので、ストレージ移行にも強い。
class AppStore extends ChangeNotifier {
  AppStore(this._prefs);

  static const _tasksKey = 'adht-tasks';
  static const _settingsKey = 'adht-settings';
  static const _legacyConsultKey = 'adht-consult'; // v1.x の相談履歴（v2.0 で廃止）

  final SharedPreferences _prefs;

  List<Task> tasks = [];
  AppSettings settings = AppSettings();

  static Future<AppStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    try {
      final rawTasks = prefs.getString(_tasksKey);
      if (rawTasks != null) {
        store.tasks = (jsonDecode(rawTasks) as List)
            .whereType<Map<String, dynamic>>()
            .map(Task.fromJson)
            .toList();
      } else {
        store.tasks = store._seedTasks();
        store._persist();
      }
      final rawSettings = prefs.getString(_settingsKey);
      if (rawSettings != null) {
        store.settings =
            AppSettings.fromJson(jsonDecode(rawSettings) as Map<String, dynamic>);
      }
    } catch (_) {
      // 破損時はシードに戻す（個人利用・消えてもよい前提、仕様 §7）
      store.tasks = store._seedTasks();
      store._persist();
    }
    // v2.0: AI機能の廃止。相談履歴を破棄し、タスクを AI フィールドなしの形で保存し直す
    await prefs.remove(_legacyConsultKey);
    store._persist();
    return store;
  }

  List<Task> _seedTasks() {
    final now = DateTime.now();
    // days == null は期限なし（v1.7）
    Task seed(String title, BrainType b, Priority p, int? days) {
      return Task(
        title: title,
        brainType: b,
        priority: p,
        deadline: days == null ? null : now.add(Duration(days: days)),
      );
    }

    return [
      seed('HDMIキャプチャの調査を行う', BrainType.leftBrain, Priority.omoi, 2),
      seed('ブログのアイキャッチ画像を作る', BrainType.rightBrain, Priority.futsuu, 1),
      seed('経費精算をやる', BrainType.leftBrain, Priority.gekiomo, 0),
      seed('新アプリのアイデアをラフに描く', BrainType.rightBrain, Priority.karui, 4),
      seed('ゴミ出しの準備', BrainType.zatsumu, Priority.karui, 0),
      seed('洗濯物を畳む', BrainType.zatsumu, Priority.futsuu, 1),
      seed('本棚を整理する', BrainType.zatsumu, Priority.karui, null),
      // 完了タブのデモ用（プロトタイプのシードと対応）
      seed('郵便物を出す', BrainType.zatsumu, Priority.karui, -1)
        ..progress = 100
        ..completedAt = now,
    ];
  }

  void _persist() {
    _prefs.setString(
        _tasksKey, jsonEncode(tasks.map((t) => t.toJson()).toList()));
    _prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  void _mutate(void Function() fn) {
    fn();
    _persist();
    notifyListeners();
  }

  /* ---------- CRUD ---------- */

  Task addTask({
    required String title,
    required BrainType brainType,
    required Priority priority,
    required DateTime? deadline, // null=期限なし（v1.7）
  }) {
    final task = Task(
      title: title,
      brainType: brainType,
      priority: priority,
      deadline: deadline,
    );
    _mutate(() => tasks.add(task));
    return task;
  }

  Task? taskById(String id) {
    for (final t in tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// 完了 = 完了タブへ保管（v1.6 で変更。v1.5 までは削除だった。仕様 §2.3）。
  /// 一覧からは消えるが、完了タブから「↩ 戻す」で復帰できる。
  void completeTask(String id) => _mutate(() {
        final t = taskById(id);
        if (t != null) t.completedAt = DateTime.now();
      });

  /// 完了タブから未完了に復帰（v1.6）
  void restoreTask(String id) => _mutate(() {
        taskById(id)?.completedAt = null;
      });

  /// 削除 = 完全に消す（完了とは別の操作）
  void deleteTask(String id) => _mutate(() {
        tasks.removeWhere((t) => t.id == id);
      });

  void updateTask(Task task, void Function(Task) fn) => _mutate(() => fn(task));

  /* ---------- 並び・抽出 ---------- */

  /// 未完了タスク（v1.6: 一覧はこちらを使う）
  List<Task> activeTasks() => tasks.where((t) => !t.isCompleted).toList();

  /// 完了タスク（完了が新しい順、v1.6 完了タブ用）
  List<Task> completedTasks() {
    final list = tasks.where((t) => t.isCompleted).toList();
    list.sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
    return list;
  }

  /// 並び替え（仕様 §2.3）。
  /// - [TaskSort.priority]（既定）: 軽い順（軽い→激重）。同じ重さなら期限が近い順、
  ///   期限なしはその中で最後。一番軽いものから始めるとエンジンがかかる（v1.3）。
  /// - [TaskSort.deadline]（v1.7）: 期限が近い順。期限なしは一番最後。同じ期限なら軽い順。
  List<Task> sorted(Iterable<Task> src, {TaskSort mode = TaskSort.priority}) {
    int byWeight(Task a, Task b) =>
        a.priority.weight.compareTo(b.priority.weight);
    // 日付単位で比較（daysLeft は期限なしで十分大きい値を返す → 最後に並ぶ）
    int byDeadline(Task a, Task b) => a.daysLeft.compareTo(b.daysLeft);
    final list = [...src];
    list.sort((a, b) {
      final first = mode == TaskSort.deadline ? byDeadline(a, b) : byWeight(a, b);
      if (first != 0) return first;
      return mode == TaskSort.deadline ? byWeight(a, b) : byDeadline(a, b);
    });
    return list;
  }

  /// タスク画面用: 設定中の並び替え（v1.7）で並べる
  List<Task> byBrain(BrainType brain) => sorted(
      activeTasks().where((t) => t.brainType == brain),
      mode: settings.taskSort);

  /* ---------- タスク編集（仕様 §2.3 v1.3） ---------- */

  /// タイトル・タイプ・Priority・期限を更新。
  void editTask(
    Task task, {
    required String title,
    required BrainType brainType,
    required Priority priority,
    required DateTime? deadline, // null=期限なし（v1.7）
  }) {
    _mutate(() {
      task.title = title;
      task.brainType = brainType;
      task.priority = priority;
      task.deadline = deadline;
    });
  }

  /* ---------- 設定 ---------- */

  /// タスク画面の並び替え（v1.7）。端末に保存し次回起動時も維持
  void setTaskSort(TaskSort sort) => _mutate(() => settings.taskSort = sort);

  void resetToSeed() => _mutate(() => tasks = _seedTasks());

  /* ---------- インポート / エクスポート（仕様 §2.4） ---------- */

  /// エクスポートJSONの形式バージョン（仕様 §2.4）。
  /// v2: progress（0-100%）追加。
  /// v3: brainType に zatsumu（雑務）、completedAt（完了日時）追加。完了タスクも含めてエクスポート。
  /// v4: deadline に null（期限なし）を許容（v1.7）。
  /// v5: AI機能の廃止（v2.0）に伴い chat / suggestions / firstStep を削除。
  /// 旧バージョン（v1〜v4）のインポートは可（欠けたフィールドはデフォルト補完、
  /// 廃止フィールドは読み捨てる）。
  static const exportFormatVersion = 5;

  String exportJson() => const JsonEncoder.withIndent('  ').convert({
        'format': 'adht-tasks',
        'version': exportFormatVersion,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'tasks': tasks.map((t) => t.toJson()).toList(),
      });

  /// JSON を検証してタスク数を返す（まだ取り込まない）。エラーならメッセージ。
  ({List<Task>? tasks, String? error}) parseImport(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (tasks: null, error: 'インポートするJSONを貼り付けてください');
    }
    Object? parsed;
    try {
      parsed = jsonDecode(trimmed);
    } catch (_) {
      return (
        tasks: null,
        error: 'JSONとして読めませんでした。コピペが途中で切れていないか確認してください'
      );
    }
    List<dynamic>? rawTasks;
    if (parsed is List) {
      rawTasks = parsed;
    } else if (parsed is Map<String, dynamic>) {
      final format = parsed['format'];
      if (format != null && format != 'adht-tasks') {
        return (tasks: null, error: '知らない形式です（format: $format）。何も変更していません');
      }
      // 互換ルール（仕様 §2.4）: 旧→新は常に可。ダウングレードインポートは非対応。
      final version = parsed['version'];
      if (version is num && version > exportFormatVersion) {
        return (
          tasks: null,
          error:
              'このJSONはより新しい形式（version ${version.toInt()}）です。アプリを更新してからインポートしてください'
        );
      }
      rawTasks = parsed['tasks'] as List?;
    }
    if (rawTasks == null) {
      return (tasks: null, error: 'tasks の配列が見つかりません。何も変更していません');
    }
    final imported = <Task>[];
    for (final r in rawTasks) {
      if (r is! Map<String, dynamic> ||
          (r['title'] is! String) ||
          (r['title'] as String).trim().isEmpty) {
        return (tasks: null, error: 'title のないタスクが含まれています。何も変更していません');
      }
      imported.add(Task.fromJson(r));
    }
    return (tasks: imported, error: null);
  }

  /// 全置き換えで取り込む
  ImportResult importTasks(List<Task> imported) {
    _mutate(() => tasks = imported);
    return ImportSuccess(imported.length);
  }
}
