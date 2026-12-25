import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/app_model.dart';
import 'src/engine_api.dart';
import 'src/screens/history_screen.dart';
import 'src/screens/home_screen.dart';
import 'src/screens/settings_screen.dart';
import 'src/theme.dart';
import 'src/widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(BlinkApp(model: AppModel(NativeEngine())..refresh()));
}

class BlinkApp extends StatelessWidget {
  const BlinkApp({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => ModelScope(
    model: model,
    child: ListenableBuilder(
      listenable: model,
      builder: (_, child) => MaterialApp(
        title: 'Blink',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: ThemeMode.values.byName(model.prefs.theme),
        home: child,
      ),
      child: const Shell(),
    ),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final model = ModelScope.of(context);
    if (!model.loaded) {
      return Scaffold(
        body: Center(
          child: model.failed
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text("Your nudges couldn't be loaded"),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: model.refresh, child: const Text('Try again')),
                  ],
                )
              : const Eyes(openness: 0, size: 40),
        ),
      );
    }
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _tab = 0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [HomeScreen(openSettings: () => setState(() => _tab = 2)), const HistoryScreen(), const SettingsScreen()],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.visibility_outlined), selectedIcon: Icon(Icons.visibility), label: 'Nudges'),
            NavigationDestination(icon: Icon(Icons.history), label: 'History'),
            NavigationDestination(icon: Icon(Icons.tune), label: 'Settings'),
          ],
        ),
      ),
    );
  }
}
