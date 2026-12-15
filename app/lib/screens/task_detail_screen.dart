import 'package:flutter/material.dart';

import '../models/task.dart';
import '../store/app_store.dart';
import '../ui/style.dart';
import 'create_task_sheet.dart';

/// ③ タスク詳細: バッジ・進捗スライダー・完了/編集/削除（仕様 §3）。
/// v2.0: AI提案（A・B・C）とチャットは廃止。
class TaskDetailScreen extends StatefulWidget {
  const TaskDetailScreen(
      {super.key, required this.store, required this.taskId});

  final AppStore store;
  final String taskId;

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  AppStore get store => widget.store;
  Task? get task => store.taskById(widget.taskId);

  Future<void> _edit() async {
    final t = task;
    if (t == null) return;
    await showTaskSheet(context, store, edit: t);
  }

  Future<void> _delete() async {
    final t = task;
    if (t == null) return;
    final ok = await showConfirmDialog(
      context,
      title: 'タスクを削除',
      message: '「${t.title}」を削除します。',
      okLabel: '削除',
    );
    if (ok && mounted) {
      store.deleteTask(t.id);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    // ストアを購読して即時反映（v1.3 バグ修正: 戻るまでUIが更新されない問題）
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final t = task;
        if (t == null) {
          // 完了・削除済み
          return const Scaffold(body: SizedBox());
        }
        return Scaffold(
          backgroundColor: AdhtColors.bg,
          appBar: AppBar(
            backgroundColor: AdhtColors.bg,
            title: const Text('タスク',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            actions: [
              TextButton(onPressed: _edit, child: const Text('編集')),
              TextButton(
                onPressed: _delete,
                child:
                    const Text('削除', style: TextStyle(color: AdhtColors.red)),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(t.title,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ProgressBattery(t.progress),
                    BrainBadge(t.brainType),
                    PriorityBadge(t.priority),
                    DeadlineBadge(t),
                  ],
                ),
              ),
              const SectionLabel('🔋 進捗'),
              _progressCard(t),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AdhtColors.green,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  store.completeTask(t.id);
                  Navigator.pop(context);
                },
                child: const Text('✓ このタスクを完了する（リストから消えます）',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 進捗スライダー（0/25/50/75/100%、仕様 §2.3 v1.4）。電池マークは表示専用。
  Widget _progressCard(Task t) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      decoration: BoxDecoration(
        color: AdhtColors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: AdhtColors.accent,
                    inactiveTrackColor: const Color(0xFFE4E4E9),
                    thumbColor: Colors.white,
                    overlayColor: AdhtColors.accent.withValues(alpha: 0.1),
                    trackHeight: 6,
                  ),
                  child: Slider(
                    value: t.progress.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 4,
                    onChanged: (v) =>
                        store.updateTask(t, (x) => x.progress = v.round()),
                  ),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text('${t.progress}%',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AdhtColors.accent)),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('0', style: TextStyle(fontSize: 10.5, color: AdhtColors.muted)),
                Text('25', style: TextStyle(fontSize: 10.5, color: AdhtColors.muted)),
                Text('50', style: TextStyle(fontSize: 10.5, color: AdhtColors.muted)),
                Text('75', style: TextStyle(fontSize: 10.5, color: AdhtColors.muted)),
                Text('100', style: TextStyle(fontSize: 10.5, color: AdhtColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
