import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/assistant/presentation/widgets/assistant_chat_sheet.dart';
import '../../features/assistant/presentation/widgets/assistant_fab.dart';
import '../../features/cart/presentation/providers/cart_provider.dart';
import '../../features/home/presentation/widgets/floating_cart_bar.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Bottom-nav shell: الرئيسية, المفضلة, طلباتي, العروض, حسابي — plus the
/// floating cart bar, which overlays Home once the cart has items, and the
/// AI assistant pill just above it.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const tabs = [
    (icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'الرئيسية'),
    (icon: Icons.favorite_border, activeIcon: Icons.favorite, label: 'المفضلة'),
    (icon: Icons.receipt_long_outlined, activeIcon: Icons.receipt_long, label: 'طلباتي'),
    (icon: Icons.local_offer_outlined, activeIcon: Icons.local_offer, label: 'العروض'),
    (icon: Icons.person_outline, activeIcon: Icons.person, label: 'حسابي'),
  ];

  static ValueKey<String> tabKey(int index) => ValueKey('nav-tab-$index');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cartShowing = ref.watch(cartItemCountProvider) > 0;
    return Scaffold(
      body: Stack(
        children: [
          navigationShell,
          if (navigationShell.currentIndex == 0)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: FloatingCartBar(onViewCart: () => context.push('/cart')),
            ),
          if (navigationShell.currentIndex == 0)
            PositionedDirectional(
              end: 16,
              // Clear of the cart bar when it shows.
              bottom: cartShowing ? 104 : 18,
              child: AssistantFab(
                onPressed: () => showAssistantSheet(context, onViewCart: () => context.push('/cart')),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _BottomBar(
        currentIndex: navigationShell.currentIndex,
        onTap: (index) => navigationShell.goBranch(
          index,
          initialLocation: index == navigationShell.currentIndex,
        ),
      ),
    );
  }
}

/// White rounded bar; the active tab's icon sits in a filled navy circle.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: AppColors.primaryDark.withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
          child: Row(
            children: [
              for (var i = 0; i < AppShell.tabs.length; i++)
                Expanded(child: _TabItem(index: i, selected: i == currentIndex, onTap: () => onTap(i))),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.index, required this.selected, required this.onTap});

  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tab = AppShell.tabs[index];
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      excludeSemantics: true,
      child: InkWell(
        key: AppShell.tabKey(index),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : Colors.transparent,
                shape: BoxShape.circle,
                boxShadow: selected
                    ? [BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4))]
                    : null,
              ),
              child: Icon(selected ? tab.activeIcon : tab.icon, color: selected ? Colors.white : AppColors.textMuted, size: 22),
            ),
            const SizedBox(height: 3),
            Text(
              tab.label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11,
                color: selected ? AppColors.primaryDark : AppColors.textMuted,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
