import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../cart/presentation/providers/cart_provider.dart';
import '../../../home/presentation/widgets/product_image.dart';
import '../../domain/assistant_models.dart';

/// The assistant's basket inside the chat: each product's picture, name,
/// quantity and price, the total (and the budget it fits), and one button
/// that puts the whole basket in the cart.
class SmartBundleCard extends ConsumerStatefulWidget {
  const SmartBundleCard({super.key, required this.bundle, this.onViewCart});

  final SmartBundle bundle;
  final VoidCallback? onViewCart;

  static const addKey = ValueKey('smart-bundle-add');
  static const viewCartKey = ValueKey('smart-bundle-view-cart');

  @override
  ConsumerState<SmartBundleCard> createState() => _SmartBundleCardState();
}

class _SmartBundleCardState extends ConsumerState<SmartBundleCard> {
  int? _added; // units added, once the button was used

  void _addAll() {
    final added = ref
        .read(cartProvider.notifier)
        .addAll(widget.bundle.lines.map((l) => (product: l.product, quantity: l.quantity)));
    setState(() => _added = added);
  }

  @override
  Widget build(BuildContext context) {
    final bundle = widget.bundle;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: [BoxShadow(color: AppColors.primaryDark.withValues(alpha: 0.06), blurRadius: 14, offset: const Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: const BoxDecoration(
              gradient: AppColors.headerGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Row(
              children: [
                const Icon(Icons.shopping_basket_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(bundle.title,
                      style: AppTextStyles.bodyMedium.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
                  child: Text('${bundle.unitCount} قطعة', style: AppTextStyles.caption.copyWith(color: Colors.white)),
                ),
              ],
            ),
          ),
          for (final line in bundle.lines) _LineRow(line: line),
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Row(
              children: [
                Text('المجموع', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(CurrencyFormatter.jod(bundle.total),
                    style: AppTextStyles.price.copyWith(color: AppColors.accent, fontSize: 17)),
              ],
            ),
          ),
          if (bundle.budget != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, size: 15, color: AppColors.success),
                  const SizedBox(width: 4),
                  Text('ضمن ميزانيتك (${CurrencyFormatter.jod(bundle.budget!)})',
                      style: AppTextStyles.caption.copyWith(color: AppColors.success)),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: _added == null ? _addButton() : _addedRow(),
          ),
        ],
      ),
    );
  }

  Widget _addButton() {
    return FilledButton(
      key: SmartBundleCard.addKey,
      onPressed: _addAll,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        minimumSize: const Size.fromHeight(46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text('أضف السلة كاملة 🛒', style: AppTextStyles.button.copyWith(color: Colors.white)),
    );
  }

  Widget _addedRow() {
    final added = _added!;
    final all = widget.bundle.unitCount;
    final String text;
    if (added == 0) {
      text = 'كل هالمنتجات موجودة بسلتك بالكمية المتوفرة';
    } else if (added < all) {
      text = 'أُضيفت $added من $all قطعة (الباقي حسب المتوفر)';
    } else {
      text = 'تمت إضافة السلة كاملة ✓';
    }
    return Row(
      children: [
        Expanded(
          child: Text(text, style: AppTextStyles.bodyMedium.copyWith(color: AppColors.success, fontWeight: FontWeight.w700)),
        ),
        if (widget.onViewCart != null)
          TextButton(
            key: SmartBundleCard.viewCartKey,
            onPressed: widget.onViewCart,
            child: Text('عرض السلة', style: AppTextStyles.bodyMedium.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
          ),
      ],
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line});

  final BundleLine line;

  @override
  Widget build(BuildContext context) {
    final p = line.product;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 0),
      child: Row(
        children: [
          SizedBox(width: 48, height: 48, child: ProductImage(product: p, radius: 12)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.nameAr, style: AppTextStyles.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('${line.quantity} × ${CurrencyFormatter.jod(p.displayPrice)}',
                    style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(CurrencyFormatter.jod(line.lineTotal), style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
