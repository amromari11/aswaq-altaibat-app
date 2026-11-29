import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../cart/presentation/providers/cart_provider.dart';
import '../../../home/domain/entities/product.dart';
import '../../../home/presentation/providers/home_providers.dart';
import '../../../home/presentation/widgets/product_card.dart';
import '../../../home/presentation/widgets/product_image.dart';

/// One active product by id (a shared link, or a card that didn't pass it along).
final productByIdProvider = FutureProvider.autoDispose.family<Product?, String>((ref, id) {
  return ref.watch(homeRepositoryProvider).fetchProduct(id);
});

/// A product's own page: big picture, name, category and price, the
/// description, similar products from the same category, and a sticky bar with
/// "أضف إلى السلة" and "اطلب الآن".
class ProductDetailsPage extends ConsumerWidget {
  const ProductDetailsPage({super.key, required this.productId, this.initial});

  final String productId;

  /// The product as the card already had it, so the page shows at once.
  final Product? initial;

  static const addKey = ValueKey('details-add');
  static const buyKey = ValueKey('details-buy');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = initial == null ? ref.watch(productByIdProvider(productId)) : AsyncData<Product?>(initial);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: loaded.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => _Missing(onRetry: () => ref.invalidate(productByIdProvider(productId))),
        data: (product) => product == null ? const _Missing() : _Details(product: product),
      ),
      bottomNavigationBar: loaded.valueOrNull == null ? null : _BuyBar(product: loaded.value!),
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final categoryName = categories.where((c) => c.id == product.categoryId).map((c) => c.nameAr).firstOrNull;
    final description = (product.description ?? '').trim();
    final top = MediaQuery.paddingOf(context).top;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
            ),
            padding: EdgeInsets.fromLTRB(16, top + 6, 16, 24),
            child: Column(
              children: [
                Row(
                  children: [
                    _RoundButton(
                      icon: Icons.arrow_back,
                      tooltip: 'رجوع',
                      onTap: () => context.canPop() ? context.pop() : context.go('/home'),
                    ),
                    Expanded(
                      child: Text(
                        product.nameAr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    FavoriteButton(productId: product.id, size: 44),
                  ],
                ),
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: 1.15,
                  child: Stack(
                    children: [
                      Positioned.fill(child: ProductImage(product: product, radius: 24)),
                      if (product.hasDiscount)
                        PositionedDirectional(
                          top: 10,
                          start: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(color: AppColors.discount, borderRadius: BorderRadius.circular(20)),
                            child: Text(
                              'خصم ${product.discountPercent}%',
                              style: AppTextStyles.bodyMedium.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(product.nameAr, style: AppTextStyles.h1.copyWith(fontSize: 22, height: 1.3)),
                        const SizedBox(height: 4),
                        Text(
                          [if (categoryName != null) categoryName, if ((product.unit ?? '').trim().isNotEmpty) product.unit!.trim()]
                              .join(' · '),
                          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        CurrencyFormatter.jod(product.displayPrice),
                        style: AppTextStyles.h1.copyWith(fontSize: 24, color: AppColors.primaryDark),
                      ),
                      if (product.hasDiscount)
                        Text(CurrencyFormatter.jod(product.price), style: AppTextStyles.priceStrikethrough),
                    ],
                  ),
                ],
              ),
              if (product.isOutOfStock) ...[
                const SizedBox(height: 10),
                Text('غير متوفر حالياً', style: AppTextStyles.bodyMedium.copyWith(color: AppColors.accent)),
              ],
              if (description.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text('الوصف', style: AppTextStyles.h3),
                const SizedBox(height: 6),
                Text(description, style: AppTextStyles.body.copyWith(color: AppColors.textSecondary, height: 1.7)),
              ],
              const SizedBox(height: 22),
              _Similar(product: product),
            ]),
          ),
        ),
      ],
    );
  }
}

/// "منتجات مشابهة": others from the same category, as small tiles.
class _Similar extends ConsumerWidget {
  const _Similar({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final others = (ref.watch(categoryProductsProvider(product.categoryId)).valueOrNull ?? const <Product>[])
        .where((p) => p.id != product.id)
        .take(12)
        .toList();
    if (others.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('منتجات مشابهة', style: AppTextStyles.h3),
        const SizedBox(height: 10),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: others.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final p = others[i];
              return InkWell(
                key: ValueKey('similar-${p.id}'),
                onTap: () => context.pushReplacement('/product/${p.id}', extra: p),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: 112,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: ProductImage(product: p, radius: 12, bordered: false)),
                      const SizedBox(height: 4),
                      Text(p.nameAr, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      Text(CurrencyFormatter.jod(p.displayPrice), style: AppTextStyles.caption.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Sticky bottom bar: add (or `− n +` once in the cart) and order now.
class _BuyBar extends ConsumerWidget {
  const _BuyBar({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quantity = ref.watch(cartProvider.select((cart) => cart[product.id]?.quantity ?? 0));
    final out = product.isOutOfStock;

    bool add() {
      final added = ref.read(cartProvider.notifier).add(product);
      if (!added) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('الكمية المتوفرة من "${product.nameAr}" هي ${product.stockQuantity} فقط.')),
        );
      }
      return added;
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        boxShadow: [BoxShadow(color: AppColors.primaryDark.withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: quantity == 0
                    ? OutlinedButton.icon(
                        key: ProductDetailsPage.addKey,
                        onPressed: out ? null : add,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary, width: 1.4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.shopping_bag_outlined),
                        label: const Text('أضف إلى السلة'),
                      )
                    : Container(
                        height: 52,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.primary, width: 1.4),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'إنقاص',
                              onPressed: () => ref.read(cartProvider.notifier).decrement(product),
                              icon: const Icon(Icons.remove, color: AppColors.primary),
                            ),
                            Expanded(
                              child: Text(
                                '$quantity في السلة',
                                textAlign: TextAlign.center,
                                style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w800, color: AppColors.primary),
                              ),
                            ),
                            IconButton(tooltip: 'زيادة', onPressed: add, icon: const Icon(Icons.add, color: AppColors.primary)),
                          ],
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: ProductDetailsPage.buyKey,
                  onPressed: out
                      ? null
                      : () {
                          if (quantity == 0 && !add()) return;
                          context.push('/cart');
                        },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: AppColors.accent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(out ? 'غير متوفر' : 'اطلب الآن'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(color: AppColors.canvas, shape: BoxShape.circle),
          child: Icon(icon, color: AppColors.primary),
        ),
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 10),
            Text(onRetry == null ? 'هذا المنتج غير متوفر حالياً.' : 'تعذر تحميل المنتج.', style: AppTextStyles.body),
            const SizedBox(height: 12),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
            TextButton(onPressed: () => context.go('/home'), child: const Text('العودة للرئيسية')),
          ],
        ),
      ),
    );
  }
}
