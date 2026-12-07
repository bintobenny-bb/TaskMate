import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../features/profile/providers/settings_providers.dart';
import '../shared/widgets/app_shell.dart';
import 'theme/app_theme.dart';

/// Root MaterialApp configured with dynamic dark/light theme and Riverpod state.
class TaskMateApp extends ConsumerWidget {
  const TaskMateApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return MaterialApp(
      title: AppConstants.appFullTitle,
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: const AppShell(),
    );
  }
}
