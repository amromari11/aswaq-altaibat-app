import '../../home/domain/entities/product.dart';

/// One product of a suggested bundle, with how many to add.
class BundleLine {
  const BundleLine({required this.product, required this.quantity, required this.lineTotal});

  final Product product;
  final int quantity;
  final double lineTotal;

  factory BundleLine.fromJson(Map<String, dynamic> json) {
    final product = Product.fromJson(Map<String, dynamic>.from(json['product'] as Map));
    final quantity = (json['quantity'] as num?)?.toInt() ?? 1;
    return BundleLine(
      product: product,
      quantity: quantity < 1 ? 1 : quantity,
      lineTotal: (json['line_total'] as num?)?.toDouble() ?? product.displayPrice * quantity,
    );
  }
}

/// A ready-made basket from the assistant: real, in-stock products whose
/// total the server has already checked against the customer's budget.
class SmartBundle {
  const SmartBundle({required this.title, required this.lines, required this.total, this.budget});

  final String title;
  final List<BundleLine> lines;
  final double total;
  final double? budget;

  int get unitCount => lines.fold(0, (sum, l) => sum + l.quantity);

  static SmartBundle? fromJson(Object? json) {
    if (json is! Map) return null;
    final lines = <BundleLine>[];
    for (final item in (json['items'] as List?) ?? const []) {
      try {
        lines.add(BundleLine.fromJson(Map<String, dynamic>.from(item as Map)));
      } catch (_) {
        // A malformed line is skipped rather than losing the whole answer.
      }
    }
    if (lines.isEmpty) return null;
    return SmartBundle(
      title: (json['title'] as String?)?.trim().isNotEmpty == true ? json['title'] as String : 'سلتك المقترحة ✨',
      lines: lines,
      total: (json['total_price'] as num?)?.toDouble() ?? lines.fold<double>(0, (s, l) => s + l.lineTotal),
      budget: (json['budget'] as num?)?.toDouble(),
    );
  }
}

class AssistantReply {
  const AssistantReply({required this.text, this.bundle, this.source});

  final String text;
  final SmartBundle? bundle;

  /// "gemini" or "local" (the server's no-AI fallback).
  final String? source;

  factory AssistantReply.fromJson(Map<String, dynamic> json) {
    return AssistantReply(
      text: (json['reply_text'] as String?)?.trim() ?? '',
      bundle: SmartBundle.fromJson(json['bundle']),
      source: json['source'] as String?,
    );
  }
}

class ChatMessage {
  const ChatMessage({required this.fromUser, required this.text, this.bundle, this.isError = false});

  final bool fromUser;
  final String text;
  final SmartBundle? bundle;

  /// "Couldn't reach the assistant" notes: shown, but not sent back as history.
  final bool isError;
}
