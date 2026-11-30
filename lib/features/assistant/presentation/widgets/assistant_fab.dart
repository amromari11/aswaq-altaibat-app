import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// The floating "مساعد الطيبات الذكي ✨" pill on the home screen.
class AssistantFab extends StatelessWidget {
  const AssistantFab({super.key, required this.onPressed});

  final VoidCallback onPressed;

  static const fabKey = ValueKey('assistant-fab');

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(30);
    // The shadow sits outside the Material, so it isn't clipped to a box.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [BoxShadow(color: AppColors.accent.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: fabKey,
          onTap: onPressed,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [AppColors.primary, AppColors.accent])),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text('مساعد الطيبات الذكي ✨', style: AppTextStyles.button.copyWith(color: Colors.white, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
