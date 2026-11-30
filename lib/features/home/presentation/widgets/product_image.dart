import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/brand_logo.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../categories/presentation/providers/category_image_provider.dart';
import '../../../categories/presentation/widgets/category_image.dart';
import '../../domain/entities/product.dart';

/// A product's picture on a white rounded tile.
///
/// With its own picture (the admin uploads these as white-background squares) it is shown whole.
/// Without one (most of the 11,000+ products for now) it shows its category's picture, framed on the
/// same white tile and marked "صورة توضيحية" so nobody mistakes it for the exact product.
class ProductImage extends ConsumerWidget {
  const ProductImage(
      {super.key,
      required this.product,
      this.radius = 14,
      this.bordered = true});

  final Product product;
  final double radius;

  /// Inner hairline border; off where the surrounding card already frames it.
  final bool bordered;

  static const fallbackKey = ValueKey('product-image-fallback');
  static const photoKey = ValueKey('product-image-photo');
  static const brandKey = ValueKey('product-image-brand');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoryUrl = ref.watch(categoryImageUrlProvider(product.categoryId));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: bordered ? Border.all(color: AppColors.border) : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: SizedBox.expand(
          child: !product.hasOwnImage
              ? _CategoryFallback(categoryUrl: categoryUrl)
              : CachedNetworkImage(
                  imageUrl: product.imageUrl!,
                  fit: BoxFit.contain,
                  // A little air around the product, like the white margin the
                  // admin adds when a picture is uploaded.
                  imageBuilder: (context, provider) => Padding(
                    key: ProductImage.photoKey,
                    padding: const EdgeInsets.all(8),
                    child: Image(image: provider, fit: BoxFit.contain),
                  ),
                  memCacheWidth: 400,
                  fadeInDuration: const Duration(milliseconds: 150),
                  placeholder: (_, __) => Shimmer.fromColors(
                    baseColor: AppColors.primaryLight,
                    highlightColor: Colors.white,
                    child: const ColoredBox(color: Colors.white),
                  ),
                  // A picture that fails to load is no worse than having none.
                  errorWidget: (_, __, ___) =>
                      _CategoryFallback(categoryUrl: categoryUrl),
                ),
        ),
      ),
    );
  }
}

class _CategoryFallback extends StatelessWidget {
  const _CategoryFallback({required this.categoryUrl});

  final String? categoryUrl;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = categoryUrl != null && categoryUrl!.isNotEmpty;
    return Padding(
      key: ProductImage.fallbackKey,
      padding: const EdgeInsets.all(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: AppColors.tile),
            // The cutout sits above the "illustrative" pill, never under it;
            // with no category picture either, the store's logo, faded.
            if (hasPhoto)
              CategoryImage(
                imageUrl: categoryUrl,
                iconColor: AppColors.textMuted,
                cacheWidth: 300,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 26),
              )
            else
              Center(
                key: ProductImage.brandKey,
                child: FractionallySizedBox(
                  widthFactor: 0.62,
                  child: Opacity(
                      opacity: 0.35,
                      child: Image.asset(BrandLogo.asset, fit: BoxFit.contain)),
                ),
              ),
            if (hasPhoto)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'صورة توضيحية',
                    maxLines: 1,
                    style: AppTextStyles.caption
                        .copyWith(fontSize: 10, color: AppColors.textSecondary),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A product's picture without the framing tile or the "illustrative" label —
/// for tiny uses (the cart bar). Its own picture, else its category's.
class ProductThumb extends ConsumerWidget {
  const ProductThumb({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoryUrl = ref.watch(categoryImageUrlProvider(product.categoryId));
    return CategoryImage(
      imageUrl: product.hasOwnImage ? product.imageUrl : categoryUrl,
      iconColor: AppColors.textMuted,
      cacheWidth: 100,
    );
  }
}
