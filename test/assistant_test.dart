import 'dart:async';

import 'package:aswaq_altaibat/core/supabase/supabase_providers.dart';
import 'package:aswaq_altaibat/features/assistant/data/assistant_repository.dart';
import 'package:aswaq_altaibat/features/assistant/domain/assistant_models.dart';
import 'package:aswaq_altaibat/features/assistant/presentation/providers/assistant_chat_provider.dart';
import 'package:aswaq_altaibat/features/assistant/presentation/widgets/assistant_chat_sheet.dart';
import 'package:aswaq_altaibat/features/assistant/presentation/widgets/smart_bundle_card.dart';
import 'package:aswaq_altaibat/features/cart/presentation/providers/cart_provider.dart';
import 'package:aswaq_altaibat/features/home/domain/entities/category.dart';
import 'package:aswaq_altaibat/features/home/domain/entities/product.dart';
import 'package:aswaq_altaibat/features/home/presentation/providers/home_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String id, String name, double price, {int stock = 20, double? discount}) => {
      'id': id,
      'category_id': 'c1',
      'name': name,
      'name_ar': name,
      'price': price,
      'discount_price': discount,
      'image_url': null,
      'unit': null,
      'stock_quantity': stock,
      'stock_status': 'in_stock',
      'is_weekly_offer': false,
      'is_app_exclusive': false,
    };

final _snackReply = {
  'reply_text': 'تكرم عينك! 🍫 جهزتلك سلة أشياء زاكية.',
  'source': 'local',
  'bundle': {
    'title': 'سلة الأشياء الزاكية 🍫',
    'budget': 10,
    'total_price': 2.25,
    'items': [
      {'product': _row('p1', 'شوكولاتة جالكسي', 0.75), 'quantity': 2, 'line_total': 1.5},
      {'product': _row('p2', 'شيبس ليز', 0.5, discount: 0.25, stock: 2), 'quantity': 3, 'line_total': 0.75},
    ],
  },
};

class _FakeAssistant implements AssistantRepository {
  final calls = <(String, List<Map<String, String>>)>[];
  Completer<AssistantReply>? pending;
  Object? error;

  @override
  Future<AssistantReply> ask(String message, {List<Map<String, String>> history = const []}) {
    calls.add((message, history));
    if (error != null) return Future.error(error!);
    pending = Completer<AssistantReply>();
    return pending!.future;
  }
}

void main() {
  group('reply parsing', () {
    test('reads the text, the bundle and its real prices', () {
      final reply = AssistantReply.fromJson(_snackReply);
      expect(reply.text, contains('تكرم'));
      final bundle = reply.bundle!;
      expect(bundle.title, 'سلة الأشياء الزاكية 🍫');
      expect(bundle.budget, 10);
      expect(bundle.total, 2.25);
      expect(bundle.unitCount, 5);
      expect(bundle.lines[1].product.displayPrice, 0.25);
    });

    test('no bundle, an empty one, or broken lines', () {
      expect(AssistantReply.fromJson({'reply_text': 'هلا'}).bundle, isNull);
      expect(SmartBundle.fromJson({'items': []}), isNull);
      final partial = SmartBundle.fromJson({
        'items': [
          {'product': _row('p1', 'سكر', 1.0), 'quantity': 1},
          {'product': 'junk'},
        ],
      })!;
      expect(partial.lines.length, 1);
      expect(partial.total, 1.0);
      expect(partial.title, isNotEmpty);
    });
  });

  group('cart addAll', () {
    ProviderContainer container() {
      final c = ProviderContainer(overrides: [currentUserProvider.overrideWithValue(null)]);
      addTearDown(c.dispose);
      return c;
    }

    test('adds every line, capped at stock, and counts the units', () {
      final c = container();
      final bundle = AssistantReply.fromJson(_snackReply).bundle!;
      final added = c.read(cartProvider.notifier).addAll(bundle.lines.map((l) => (product: l.product, quantity: l.quantity)));
      expect(added, 4); // 2 chocolate + only 2 chips in stock
      expect(c.read(cartProvider.notifier).quantityOf('p1'), 2);
      expect(c.read(cartProvider.notifier).quantityOf('p2'), 2);

      // Again: chocolate grows, chips are already at stock.
      expect(c.read(cartProvider.notifier).addAll(bundle.lines.map((l) => (product: l.product, quantity: l.quantity))), 2);
      expect(c.read(cartProvider.notifier).quantityOf('p1'), 4);
    });

    test('skips out-of-stock products', () {
      final c = container();
      final gone = Product.fromJson({..._row('p9', 'نفد', 1.0), 'stock_status': 'out_of_stock'});
      expect(c.read(cartProvider.notifier).addAll([(product: gone, quantity: 1)]), 0);
      expect(c.read(cartProvider), isEmpty);
    });
  });

  group('chat sheet', () {
    late _FakeAssistant fake;
    late ProviderContainer container;
    var viewedCart = 0;

    Future<void> pumpSheet(WidgetTester tester) async {
      fake = _FakeAssistant();
      viewedCart = 0;
      tester.view.physicalSize = const Size(2200, 1400); // test font is wide: room for all four starter chips
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      container = ProviderContainer(overrides: [
        currentUserProvider.overrideWithValue(null),
        assistantRepositoryProvider.overrideWithValue(fake),
        categoriesProvider.overrideWith((ref) async => const [Category(id: 'c1', name: 'Snacks', nameAr: 'سناكس')]),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: AssistantChatSheet(onViewCart: () => viewedCart++)),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('a starter chip asks, shows typing, then the bundle card adds everything', (tester) async {
      await pumpSheet(tester);
      expect(find.text('مساعد الطيبات الذكي ✨'), findsOneWidget);
      for (final s in assistantStarters) {
        expect(find.text(s), findsOneWidget);
      }

      await tester.tap(find.text('🍫 سلة أشياء زاكية بـ 10 دنانير'));
      await tester.pump();
      expect(fake.calls.single.$1, '🍫 سلة أشياء زاكية بـ 10 دنانير');
      expect(find.byKey(AssistantChatSheet.typingKey), findsOneWidget);

      fake.pending!.complete(AssistantReply.fromJson(_snackReply));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(AssistantChatSheet.typingKey), findsNothing);
      expect(find.text('سلة الأشياء الزاكية 🍫'), findsOneWidget);
      expect(find.text('شوكولاتة جالكسي'), findsOneWidget);
      expect(find.text('2.250 د.أ'), findsOneWidget);
      expect(find.text('ضمن ميزانيتك (10.000 د.أ)'), findsOneWidget);

      await tester.ensureVisible(find.byKey(SmartBundleCard.addKey));
      await tester.tap(find.byKey(SmartBundleCard.addKey));
      await tester.pump();
      expect(container.read(cartItemCountProvider), 4);
      expect(find.text('أُضيفت 4 من 5 قطعة (الباقي حسب المتوفر)'), findsOneWidget);

      await tester.tap(find.byKey(SmartBundleCard.viewCartKey));
      expect(viewedCart, 1);
    });

    testWidgets('typed messages send the conversation so far as history', (tester) async {
      await pumpSheet(tester);
      await tester.enterText(find.byKey(AssistantChatSheet.inputKey), 'سلة مونة بـ 10 دنانير');
      await tester.tap(find.byKey(AssistantChatSheet.sendKey));
      await tester.pump();
      fake.pending!.complete(const AssistantReply(text: 'ولا يهمك!'));
      await tester.pump();

      await tester.enterText(find.byKey(AssistantChatSheet.inputKey), 'خليها بـ 15');
      await tester.tap(find.byKey(AssistantChatSheet.sendKey));
      await tester.pump();
      expect(fake.calls.last.$1, 'خليها بـ 15');
      expect(fake.calls.last.$2, [
        {'role': 'user', 'text': 'سلة مونة بـ 10 دنانير'},
        {'role': 'assistant', 'text': 'ولا يهمك!'},
      ]);
      fake.pending!.complete(const AssistantReply(text: 'تمام'));
      await tester.pump();
    });

    testWidgets('an unreachable assistant shows a friendly note, not an error screen', (tester) async {
      await pumpSheet(tester);
      fake.error = Exception('offline');
      await tester.tap(find.text('🔥 شو أقوى العروض؟'));
      await tester.pump();
      await tester.pump();
      expect(find.text(assistantOfflineText), findsOneWidget);
      // The failed exchange isn't sent back as history.
      fake.error = null;
      await tester.tap(find.widgetWithText(ActionChip, '🔥 شو أقوى العروض؟'));
      await tester.pump();
      expect(fake.calls.last.$2, [
        {'role': 'user', 'text': '🔥 شو أقوى العروض؟'},
      ]);
      fake.pending!.complete(const AssistantReply(text: 'تمام'));
      await tester.pump();
    });
  });
}
