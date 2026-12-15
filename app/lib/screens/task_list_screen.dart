import 'package:flutter/material.dart';

import '../models/task.dart';
import '../store/app_store.dart';
import '../ui/style.dart';
import 'task_detail_screen.dart';

enum BrainFilter { all, leftBrain, rightBrain, zatsumu, done }

/// ① タスク一覧（仕様 §3 ①、v1.6）。
/// 大見出しなしで画面を広く使う。「すべて」は左脳/右脳/雑務の均等3分割、
/// フィルタは「すべて→左脳→右脳→雑務→完了」の5タブ。
class TaskListScreen extends StatefulWidget {
  const TaskListScreen({super.key, required this.store});

  final AppStore store;

  @override
  State<TaskListScreen> createState() => _TaskListScreenState();
}

class _TaskListScreenState extends State<TaskListScreen> {
  BrainFilter _filter = BrainFilter.all;

  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: _SegmentedFilter(
              value: _filter,
              onChanged: (f) => setState(() => _filter = f),
            ),
          ),
          // 並び替え（v1.7）。完了タブは「完了が新しい順」固定なので出さない
          if (_filter != BrainFilter.done)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: _SortToggle(
                value: store.settings.taskSort,
                onChanged: store.setTaskSort,
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_filter == BrainFilter.done) return _doneList();

    if (store.activeTasks().isEmpty) {
      return const Center(
        child: Text(
          '🎉\nタスクゼロ！\n「＋」からタスクを追加できます',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, height: 1.8, color: AdhtColors.muted),
        ),
      );
    }
    if (_filter == BrainFilter.all) return _splitColumns();

    final brain = switch (_filter) {
      BrainFilter.rightBrain => BrainType.rightBrain,
      BrainFilter.zatsumu => BrainType.zatsumu,
      _ => BrainType.leftBrain,
    };
    final tasks = store.byBrain(brain);
    if (tasks.isEmpty) {
      return const Center(
        child: Text('🎉 このタイプのタスクはゼロ！',
            style: TextStyle(fontSize: 14, color: AdhtColors.muted)),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: [
        for (final t in tasks) ...[
          _TaskCard(store: store, task: t),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  /// 完了タブ（v1.6）: 完了が新しい順。「↩ 戻す」で復帰
  Widget _doneList() {
    final done = store.completedTasks();
    if (done.isEmpty) {
      return const Center(
        child: Text('🗂\n完了したタスクはまだありません',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.8, color: AdhtColors.muted)),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: [
        for (final t in done) ...[
          _DoneCard(store: store, task: t),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  /// 「すべて」= 画面を縦3分割。左脳（青）/ 右脳（オレンジ）/ 雑務（グレー）を各33%（v1.6）
  Widget _splitColumns() {
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          // 画面いっぱいまで背景を伸ばす
          minHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _BrainColumn(
                  store: store,
                  brain: BrainType.leftBrain,
                  emptyText: '論理・事務系は\nゼロ 🎉',
                ),
              ),
              Container(width: 1.5, color: Colors.white),
              Expanded(
                child: _BrainColumn(
                  store: store,
                  brain: BrainType.rightBrain,
                  emptyText: '創造・直感系は\nゼロ 🎉',
                ),
              ),
              Container(width: 1.5, color: Colors.white),
              Expanded(
                child: _BrainColumn(
                  store: store,
                  brain: BrainType.zatsumu,
                  emptyText: '雑務は\nゼロ 🎉',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentedFilter extends StatelessWidget {
  const _SegmentedFilter({required this.value, required this.onChanged});

  final BrainFilter value;
  final ValueChanged<BrainFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(BrainFilter f, String label) {
      final active = value == f;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(f),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: active ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: active
                  ? [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 4,
                          offset: const Offset(0, 1)),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0xFFE3E3E8),
        borderRadius: BorderRadius.circular(10),
      ),
      // UIルール: 左脳が右脳より左、雑務は最後（仕様 §2.3）
      child: Row(
        children: [
          seg(BrainFilter.all, 'すべて'),
          const SizedBox(width: 2),
          seg(BrainFilter.leftBrain, '🧮 左脳'),
          const SizedBox(width: 2),
          seg(BrainFilter.rightBrain, '🎨 右脳'),
          const SizedBox(width: 2),
          seg(BrainFilter.zatsumu, '🧹 雑務'),
          const SizedBox(width: 2),
          seg(BrainFilter.done, '✅ 完了'),
        ],
      ),
    );
  }
}

/// 並び替えトグル（仕様 §2.3 v1.7）: Priority順 / 期限順。
/// 表示領域を削らないよう右寄せの細い1行。
class _SortToggle extends StatelessWidget {
  const _SortToggle({required this.value, required this.onChanged});

  final TaskSort value;
  final ValueChanged<TaskSort> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(TaskSort s) {
      final active = value == s;
      return GestureDetector(
        onTap: () => onChanged(s),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: active
                ? [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 3,
                        offset: const Offset(0, 1)),
                  ]
                : null,
          ),
          child: Text(
            s.label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        const Text('並び替え',
            style: TextStyle(fontSize: 11, color: AdhtColors.muted)),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: const Color(0xFFE3E3E8),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              seg(TaskSort.priority),
              const SizedBox(width: 2),
              seg(TaskSort.deadline),
            ],
          ),
        ),
      ],
    );
  }
}

class _BrainColumn extends StatelessWidget {
  const _BrainColumn({
    required this.store,
    required this.brain,
    required this.emptyText,
  });

  final AppStore store;
  final BrainType brain;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final tasks = store.byBrain(brain);
    return Container(
      color: AdhtColors.columnBg(brain),
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
            decoration: BoxDecoration(
              color: AdhtColors.brain(brain),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12), blurRadius: 8),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(brain.label,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('${tasks.length}',
                      style: const TextStyle(
                          fontSize: 10.5,
                          height: 1.6,
                          color: Colors.white,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (tasks.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.9), width: 1.5),
              ),
              child: Text(emptyText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 11, height: 1.7, color: AdhtColors.muted)),
            )
          else
            for (final t in tasks) ...[
              _TaskCard(store: store, task: t, dense: true),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

/// タスクカード（v1.6: 2行で完結。1行目=タイトル / 2行目=電池・Priority・残N日）。
/// 完了ポチは廃止 — 完了はタスク詳細から。
/// タイプは列・フィルタで分かるためバッジなし。
class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.store, required this.task, this.dense = false});

  final AppStore store;
  final Task task;
  final bool dense; // 3分割カラム内はさらに詰める

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => TaskDetailScreen(store: store, taskId: task.id)),
      ),
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: dense ? 8 : 11, vertical: dense ? 8 : 9),
        decoration: BoxDecoration(
          color: AdhtColors.card,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.05), blurRadius: 3),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: dense ? 12 : 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3)),
            SizedBox(height: dense ? 4 : 5),
            Wrap(
              spacing: dense ? 2 : 4,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ProgressBattery(task.progress, dense: dense),
                PriorityBadge(task.priority, dense: dense),
                DeadlineBadge(task, dense: dense),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 完了タブのカード（v1.6）。タップでは開かず「↩ 戻す」だけ
class _DoneCard extends StatelessWidget {
  const _DoneCard({required this.store, required this.task});

  final AppStore store;
  final Task task;

  @override
  Widget build(BuildContext context) {
    final done = task.completedAt!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AdhtColors.card.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(task.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: AdhtColors.muted,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: AdhtColors.muted)),
          const SizedBox(height: 5),
          Row(
            children: [
              BrainBadge(task.brainType),
              const SizedBox(width: 4),
              AdhtBadge('✓ ${done.month}/${done.day} 完了',
                  background: const Color(0xFFF0F0F5),
                  foreground: AdhtColors.muted),
              const Spacer(),
              GestureDetector(
                onTap: () => store.restoreTask(task.id),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AdhtColors.accentWeak,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('↩ 戻す',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AdhtColors.accent)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
