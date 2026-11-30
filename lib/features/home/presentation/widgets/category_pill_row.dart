import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../categories/presentation/widgets/category_image.dart';
import '../../domain/entities/category.dart';

/// Horizontal category pills: "الكل" first, then each category with its
/// picture in a small circle. The active pill is filled with the brand navy.
class CategoryPillRow extends StatelessWidget {
  const CategoryPillRow({
    super.key,
    required this.categories,
    required this.onSelected,
    required this.onAll,
    this.selectedCategoryId,
  });

  final List<Category> categories;
  final String? selectedCategoryId;
  final ValueChanged<Category> onSelected;

  /// "الكل": back to the whole store.
  final VoidCallback onAll;

  static const allKey = ValueKey('category-pill-all');
  static ValueKey<String> pillKey(String id) => ValueKey('category-pill-$id');

  @override
  Widget build(BuildContext context) {
    // Tall enough for the user's text size, so a larger system font grows the row.
    final height = 48 + MediaQuery.textScalerOf(context).scale(13) - 13;
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _Pill(
              key: allKey,
              label: 'الكل',
              selected: selectedCategoryId == null,
              onTap: onAll,
              leading: const Icon(Icons.shopping_basket_outlined, size: 18),
            );
          }
          final category = categories[index - 1];
          return _Pill(
            key: pillKey(category.id),
            label: category.nameAr,
            selected: category.id == selectedCategoryId,
            onTap: () => onSelected(category),
            leading: ClipOval(
              child: Container(
                width: 30,
                height: 30,
                color: Colors.white,
                child: CategoryImage(
                    imageUrl: category.imageUrl,
                    cacheWidth: 90,
                    padding: const EdgeInsets.all(2)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(
      {super.key,
      required this.label,
      required this.selected,
      required this.onTap,
      required this.leading});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget leading;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : AppColors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(30),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 14, 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
                color: selected ? AppColors.primary : AppColors.border),
            boxShadow: selected
                ? [
                    BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.25),
                        blurRadius: 10,
                        offset: const Offset(0, 4))
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconTheme(
                data: IconThemeData(
                    color: selected ? Colors.white : AppColors.primary),
                child: SizedBox(
                    width: 30, height: 30, child: Center(child: leading)),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                style: AppTextStyles.bodyMedium.copyWith(
                    color: fg, fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
