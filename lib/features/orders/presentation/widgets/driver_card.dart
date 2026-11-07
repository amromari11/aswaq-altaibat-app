import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/external_launcher.dart';
import '../../../../core/utils/jordan_phone.dart';

const _whatsappGreen = Color(0xFF25D366);

/// Who is bringing the order — ride-hailing style: the driver, their vehicle and
/// plate, and big call / WhatsApp buttons.
///
/// Uses the driver's own number when there is one; otherwise the buttons reach
/// the shop ([storePhone]) and say so. With no number at all the card still
/// shows that the order is on its way.
class DriverCard extends ConsumerWidget {
  const DriverCard({
    super.key,
    this.name,
    this.driverPhone,
    this.storePhone,
    this.vehicleType,
    this.vehicleLine,
    this.plateNumber,
  });

  final String? name;

  /// E.164 (+962791112233).
  final String? driverPhone;

  /// The shop's number, as typed in the store settings (e.g. 0791112222).
  final String? storePhone;

  /// 'scooter' or 'car' (backend 021).
  final String? vehicleType;

  /// "سكوتر SYM - أبيض".
  final String? vehicleLine;

  /// Jordanian plate, e.g. 12-34567.
  final String? plateNumber;

  static const callKey = ValueKey('driver-call');
  static const chatKey = ValueKey('driver-chat');
  static const plateKey = ValueKey('driver-plate');

  /// '+962791112233' for either spelling, or null when it isn't a Jordanian mobile.
  static String? _e164(String? raw) => raw == null ? null : JordanPhone.normalize(raw);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final driver = _e164(driverPhone);
    final shop = _e164(storePhone);
    final phone = driver ?? shop;
    final usingShop = driver == null && shop != null;
    final hasName = name != null && name!.trim().isNotEmpty;
    final hasPlate = plateNumber != null && plateNumber!.trim().isNotEmpty;
    final launch = ref.read(externalLauncherProvider);

    Future<void> open(Uri uri) async {
      final ok = await launch(uri);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح التطبيق على هذا الجهاز.')));
      }
    }

    final subtitle = usingShop
        ? 'للتواصل اتصل بالمتجر'
        : (phone != null ? JordanPhone.toLocal(phone) : 'في طريقه إليك');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Avatar(initials: hasName ? _initials(name!) : null, isCar: vehicleType == 'car'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasName ? name!.trim() : 'سائق التوصيل',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h3.copyWith(fontSize: 17),
                    ),
                    Text(
                      subtitle,
                      textDirection: (!usingShop && phone != null) ? TextDirection.ltr : null,
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              if (hasPlate) ...[
                const SizedBox(width: 8),
                JordanPlate(key: plateKey, number: plateNumber!.trim()),
              ],
            ],
          ),
          // The vehicle gets its own full-width row so a long model is never cut
          // off by the plate.
          if (vehicleLine != null && vehicleLine!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: AppColors.canvas, borderRadius: BorderRadius.circular(12)),
              child: Text(
                '${vehicleType == 'car' ? '🚗' : '🛵'} ${vehicleLine!.trim()}',
                style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
          if (phone != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: callKey,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => open(Uri(scheme: 'tel', path: phone)),
                    icon: const Icon(Icons.call, size: 20),
                    label: Text(usingShop ? 'اتصال بالمتجر' : 'اتصال'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: chatKey,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF128C4A),
                      side: const BorderSide(color: _whatsappGreen, width: 1.4),
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => open(Uri.https('wa.me', '/${phone.substring(1)}')),
                    icon: const Icon(Icons.chat_bubble_outline, size: 20, color: _whatsappGreen),
                    label: const Text('واتساب'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// First letters of the first two words ('خالد أحمد' -> 'خأ').
  static String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '؟';
    final letters = words.take(2).map((w) => String.fromCharCode(w.runes.first)).join();
    return letters;
  }
}

/// Initials in a navy circle, with a small vehicle badge on its corner.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.initials, required this.isCar});

  final String? initials;
  final bool isCar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 56,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: initials != null
                ? Text(initials!, style: AppTextStyles.bodyMedium.copyWith(color: Colors.white, fontWeight: FontWeight.w800))
                : const Icon(Icons.delivery_dining, color: Colors.white),
          ),
          PositionedDirectional(
            end: -2,
            bottom: -2,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Icon(isCar ? Icons.directions_car : Icons.two_wheeler, size: 14, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// A Jordanian licence plate: white plate, black digits, and the
/// "الأردن / JORDAN" strip on the left.
class JordanPlate extends StatelessWidget {
  const JordanPlate({super.key, required this.number});

  final String number;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.black87, width: 1.6),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: const BoxDecoration(
                  border: Border(right: BorderSide(color: Colors.black54, width: 1)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('الأردن', style: AppTextStyles.caption.copyWith(fontSize: 8, height: 1.1, color: Colors.black87, fontWeight: FontWeight.w700)),
                    Text('JORDAN', style: AppTextStyles.caption.copyWith(fontSize: 7, height: 1.1, color: Colors.black87, letterSpacing: 0.4)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  number,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: Colors.black,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    letterSpacing: 0.8,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
