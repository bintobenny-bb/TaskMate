import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/utils/countdown_utils.dart';
import '../providers/task_providers.dart';

/// Live ticking countdown badge that adapts color to deadline urgency.
class CountdownBadge extends ConsumerWidget {
  const CountdownBadge({
    super.key,
    required this.dueDateTime,
    required this.isCompleted,
    this.compact = false,
  });

  final DateTime dueDateTime;
  final bool isCompleted;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(currentTimeProvider);
    final info = CountdownUtils.compute(
      dueDateTime: dueDateTime,
      now: now,
      isCompleted: isCompleted,
    );
    final colors = context.appColors;

    final Color toneColor = switch (info.urgency) {
      CountdownUrgency.completed => colors.success,
      CountdownUrgency.normal => colors.textSecondary,
      CountdownUrgency.approaching => colors.warning,
      CountdownUrgency.critical => colors.danger,
      CountdownUrgency.overdue => colors.danger,
    };

    final IconData icon = switch (info.urgency) {
      CountdownUrgency.completed => Icons.check_circle_outline_rounded,
      CountdownUrgency.normal => Icons.schedule_rounded,
      CountdownUrgency.approaching => Icons.hourglass_bottom_rounded,
      CountdownUrgency.critical => Icons.alarm_on_rounded,
      CountdownUrgency.overdue => Icons.error_outline_rounded,
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 9 : 12,
        vertical: compact ? 5 : 7,
      ),
      decoration: BoxDecoration(
        color: toneColor.withValues(
          alpha: info.urgency == CountdownUrgency.normal ? 0.1 : 0.14,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: toneColor.withValues(
            alpha: info.urgency == CountdownUrgency.normal ? 0.25 : 0.45,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 14 : 16, color: toneColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              compact ? info.compactText : info.formattedText,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: toneColor,
                fontSize: compact ? 11.5 : 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
