import 'dart:convert';

import 'package:adht/models/task.dart';
import 'package:adht/signing_expiry.dart';
import 'package:adht/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v1.7: 期限なし・並び替え（仕様 §2.3 / §2.4）
void main() {
  final now = DateTime.now();
  Task t(String title, Priority p, int? days) => Task(
        title: title,
        brainType: BrainType.leftBrain,
        priority: p,
        deadline: days == null ? null : now.add(Duration(days: days)),
      );

  Future<AppStore> newStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore(await SharedPreferences.getInstance());
  }

  test('期限順: 期限が近い順、期限なしは一番最後、同じ期限は軽い順', () async {
    final store = await newStore();
    final list = store.sorted([
      t('none-light', Priority.karui, null),
      t('d3', Priority.karui, 3),
      t('over', Priority.gekiomo, -2),
      t('d0-heavy', Priority.omoi, 0),
      t('d0-light', Priority.karui, 0),
      t('none-heavy', Priority.gekiomo, null),
    ], mode: TaskSort.deadline);
    expect(list.map((x) => x.title).toList(),
        ['over', 'd0-light', 'd0-heavy', 'd3', 'none-light', 'none-heavy']);
  });

  test('Priority順: 軽い順、同じ重さでは期限なしが最後', () async {
    final store = await newStore();
    final list = store.sorted([
      t('light-none', Priority.karui, null),
      t('heavy-d0', Priority.gekiomo, 0),
      t('light-d5', Priority.karui, 5),
    ]);
    expect(list.map((x) => x.title).toList(),
        ['light-d5', 'light-none', 'heavy-d0']);
  });

  test('期限なしは JSON で null として往復し、エクスポートは version 5', () async {
    final store = await newStore();
    store.tasks = [t('a', Priority.karui, null), t('b', Priority.karui, 1)];
    final json = jsonDecode(store.exportJson()) as Map<String, dynamic>;
    expect(json['version'], 5);
    expect((json['tasks'] as List)[0]['deadline'], isNull);
    final back = store.parseImport(store.exportJson()).tasks!;
    expect(back[0].hasDeadline, isFalse);
    expect(back[1].hasDeadline, isTrue);
  });

  test('旧形式（deadline 欠落）は従来どおり翌日で補完', () {
    final task = Task.fromJson({'title': 'old', 'priority': 'karui'});
    expect(task.hasDeadline, isTrue);
    expect(task.daysLeft, 1);
  });

  test('v2.0: 旧形式のAIフィールドは読み捨て、エクスポートにも出さない', () {
    final task = Task.fromJson({
      'title': 'old',
      'priority': 'karui',
      'chat': [
        {'role': 'user', 'text': 'x'}
      ],
      'suggestions': ['a', 'b', 'c'],
      'firstStep': 'a',
      'progress': 50,
    });
    expect(task.progress, 50);
    final json = task.toJson();
    expect(json.containsKey('chat'), isFalse);
    expect(json.containsKey('suggestions'), isFalse);
    expect(json.containsKey('firstStep'), isFalse);
  });

  test('v2.0: 起動時に v1.x の保存データからタスクを引き継ぎ、相談履歴は破棄', () async {
    SharedPreferences.setMockInitialValues({
      'adht-tasks': jsonEncode([
        {
          'id': 't1',
          'title': '引き継ぐタスク',
          'brainType': 'zatsumu',
          'priority': 'omoi',
          'deadline': null,
          'chat': [],
          'suggestions': ['a'],
          'firstStep': 'a',
          'progress': 75,
          'completedAt': null,
        }
      ]),
      'adht-settings':
          jsonEncode({'tone': 'tsukkomi', 'briefingHour': 7, 'taskSort': 'deadline'}),
      'adht-consult': jsonEncode([
        {'role': 'user', 'text': 'hi'}
      ]),
    });
    final store = await AppStore.load();
    expect(store.tasks.single.title, '引き継ぐタスク');
    expect(store.tasks.single.progress, 75);
    expect(store.tasks.single.brainType, BrainType.zatsumu);
    expect(store.tasks.single.hasDeadline, isFalse);
    expect(store.settings.taskSort, TaskSort.deadline);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('adht-consult'), isFalse);
    expect(prefs.getString('adht-tasks')!.contains('firstStep'), isFalse);
  });

  test('並び替え設定は保存・復元される（既定は Priority順）', () {
    expect(AppSettings.fromJson({}).taskSort, TaskSort.priority);
    final s = AppSettings(taskSort: TaskSort.deadline);
    expect(AppSettings.fromJson(s.toJson()).taskSort, TaskSort.deadline);
  });

  test('v2.2: 署名期限の残り日数は日付単位、入れ直す日（期限日）が0', () {
    final expiry = DateTime(2026, 12, 22, 17, 38, 19);
    int left(DateTime now) => SigningStatus.daysLeftUntil(expiry, now: now);
    expect(left(DateTime(2026, 12, 15, 18, 0)), 7); // 入れ直した直後
    expect(left(DateTime(2026, 12, 15, 23, 59)), 7);
    expect(left(DateTime(2026, 12, 16, 0, 0)), 6); // 0:00 に1つ減る
    expect(left(DateTime(2026, 12, 21, 23, 59)), 1);
    expect(left(DateTime(2026, 12, 22, 0, 0)), 0); // 期限日は朝から 0
    expect(left(DateTime(2026, 12, 22, 17, 0)), 0);
    expect(left(DateTime(2026, 12, 25)), 0); // 期限切れ後も 0
  });
}
