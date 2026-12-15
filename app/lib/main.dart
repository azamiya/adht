import 'package:flutter/material.dart';

import 'screens/create_task_sheet.dart';
import 'screens/settings_screen.dart';
import 'screens/task_list_screen.dart';
import 'store/app_store.dart';
import 'ui/style.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.load();
  runApp(AdhtApp(store: store));
}

class AdhtApp extends StatelessWidget {
  const AdhtApp({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ADHT',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AdhtColors.bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AdhtColors.accent,
          surface: AdhtColors.bg,
        ),
        fontFamilyFallback: const ['Hiragino Sans'],
      ),
      home: HomeShell(store: store),
    );
  }
}

/// タブシェル: ☑︎タスク / ⚙︎設定（v2.0: 「今日」「相談」タブは廃止。仕様 §2.2）
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store});

  final AppStore store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        return Scaffold(
          body: IndexedStack(
            index: _tab,
            children: [
              TaskListScreen(store: store),
              SettingsScreen(store: store),
            ],
          ),
          floatingActionButton: _tab == 0
              ? FloatingActionButton(
                  // 保存したら一覧に戻る（v2.0）
                  onPressed: () => showTaskSheet(context, store),
                  backgroundColor: AdhtColors.accent,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                  child: const Icon(Icons.add, size: 30),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            backgroundColor: const Color(0xFFF9F9FB),
            indicatorColor: AdhtColors.accentWeak,
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.check_box_outlined), label: 'タスク'),
              NavigationDestination(
                  icon: Icon(Icons.settings_outlined), label: '設定'),
            ],
          ),
        );
      },
    );
  }
}
