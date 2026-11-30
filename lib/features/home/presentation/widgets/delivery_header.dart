import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/brand_logo.dart';
import '../../../cart/presentation/providers/cart_provider.dart';
import '../../../cart/presentation/providers/fulfillment_providers.dart';
import '../../../location/presentation/providers/delivery_eta_provider.dart';
import '../../../location/presentation/providers/location_providers.dart';

/// Top of Home, on white:
///
///   [logo]                       [⚡ التوصيل خلال 30–35 دقيقة]
///   التوصيل إلى                                  [🛍 3]
///   📍 المنزل · الزرقاء ▾
class DeliveryHeader extends ConsumerWidget {
  const DeliveryHeader({super.key});

  static const cartKey = ValueKey('header-cart');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eta = ref.watch(deliveryEtaProvider);
    final address = ref.watch(selectedAddressProvider);
    final zone = ref.watch(selectedZoneProvider);
    final planner = ref.watch(slotPlannerProvider);
    final now = ref.watch(clockProvider)();
    final closed = planner != null && !planner.isOpenAt(now);
    final location = address == null
        ? 'حدد موقع التوصيل'
        : '${address.label} · ${zone?.nameAr ?? ''}';
    final cartCount = ref.watch(cartProvider.select((cart) =>
        cart.values.fold<int>(0, (sum, item) => sum + item.quantity)));

    return Container(
      width: double.infinity,
      color: AppColors.surface,
      padding: EdgeInsets.fromLTRB(
          16, MediaQuery.of(context).padding.top + 8, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Flexible(child: BrandLogo(height: 38)),
              const SizedBox(width: 8),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(20)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bolt, color: AppColors.accent, size: 18),
                    const SizedBox(width: 2),
                    Text(
                      'التوصيل خلال',
                      style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      eta == null ? 'أسرع ما يمكن' : etaRangeLabel(eta),
                      key: const ValueKey('delivery-eta'),
                      style: AppTextStyles.caption.copyWith(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => context.push('/addresses'),
                  borderRadius: BorderRadius.circular(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('التوصيل إلى',
                          style: AppTextStyles.caption
                              .copyWith(color: AppColors.textSecondary)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.location_on,
                              color: AppColors.accent, size: 18),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodyMedium.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w800),
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down,
                              color: AppColors.textSecondary, size: 20),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _CartPill(count: cartCount, onTap: () => context.push('/cart')),
            ],
          ),
          if (closed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                key: const ValueKey('store-closed-chip'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'المتجر مغلق الآن — نفتح ${planner.settings.hoursLabel.split(' – ').first} ويمكنك جدولة طلبك',
                  style: AppTextStyles.caption.copyWith(
                      color: AppColors.accentDark, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Dark navy pill: shopping bag and how many items are in the cart.
class _CartPill extends StatelessWidget {
  const _CartPill({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'السلة، $count منتج',
      child: InkWell(
        key: DeliveryHeader.cartKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 4))
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shopping_bag_outlined,
                  color: Colors.white, size: 20),
              const SizedBox(width: 6),
              Text('$count',
                  style: AppTextStyles.bodyMedium.copyWith(
                      color: Colors.white, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}
