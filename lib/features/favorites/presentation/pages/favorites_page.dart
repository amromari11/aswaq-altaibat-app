import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../home/presentation/widgets/product_grid.dart';
import '../providers/favorites_providers.dart';

/// المفضلة: the products the shopper hearted, ready to add to the cart.
class FavoritesPage extends ConsumerWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(favoritesProvider);
    final products = ref.watch(favoriteProductsProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('المفضلة')),
      body: ids.isEmpty
          ? _Empty(onBrowse: () => context.go('/home'))
          : products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(favoriteProductsProvider),
                  child: const Text('تعذر تحميل المفضلة — إعادة المحاولة'),
                ),
              ),
              data: (list) => list.isEmpty
                  ? _Empty(onBrowse: () => context.go('/home'))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                      children: [ProductGrid(products: list)],
                    ),
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: const BoxDecoration(color: AppColors.primaryLight, shape: BoxShape.circle),
              child: const Icon(Icons.favorite_border, size: 40, color: AppColors.accent),
            ),
            const SizedBox(height: 16),
            Text('لا توجد منتجات في المفضلة بعد', style: AppTextStyles.h3, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              'اضغط على ♡ في أي منتج لتجده هنا بسرعة في المرة القادمة.',
              style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            FilledButton(onPressed: onBrowse, child: const Text('تصفح المنتجات')),
          ],
        ),
      ),
    );
  }
}
