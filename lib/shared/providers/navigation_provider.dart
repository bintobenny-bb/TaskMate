import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Controls the active bottom navigation tab index (0..4).
class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) => state = index;
}

final selectedTabProvider = NotifierProvider<SelectedTabNotifier, int>(
  SelectedTabNotifier.new,
);
