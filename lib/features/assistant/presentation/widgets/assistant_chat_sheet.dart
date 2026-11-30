import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/assistant_models.dart';
import '../providers/assistant_chat_provider.dart';
import 'smart_bundle_card.dart';

/// Opens the assistant chat as a tall bottom sheet. [onViewCart] runs after
/// the sheet closes from a bundle's "عرض السلة".
Future<void> showAssistantSheet(BuildContext context, {VoidCallback? onViewCart}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.canvas,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.92,
      child: AssistantChatSheet(
        onViewCart: onViewCart == null
            ? null
            : () {
                Navigator.pop(sheetContext);
                onViewCart();
              },
      ),
    ),
  );
}

class AssistantChatSheet extends ConsumerStatefulWidget {
  const AssistantChatSheet({super.key, this.onViewCart});

  final VoidCallback? onViewCart;

  static const inputKey = ValueKey('assistant-input');
  static const sendKey = ValueKey('assistant-send');
  static const typingKey = ValueKey('assistant-typing');

  @override
  ConsumerState<AssistantChatSheet> createState() => _AssistantChatSheetState();
}

class _AssistantChatSheetState extends ConsumerState<AssistantChatSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty) return;
    _input.clear();
    ref.read(assistantChatProvider.notifier).send(text);
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(assistantChatProvider);
    ref.listen(assistantChatProvider, (prev, next) {
      if (prev?.messages.length != next.messages.length || prev?.sending != next.sending) _scrollToEnd();
    });

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          _Header(onReset: chat.messages.isEmpty ? null : () => ref.read(assistantChatProvider.notifier).reset()),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              children: [
                const _Bubble(
                  message: ChatMessage(
                    fromUser: false,
                    text: 'أهلين فيك! 👋 أنا مساعد الطيبات الذكي. بجهزلك سلة حسب ميزانيتك من المنتجات المتوفرة، '
                        'بقترحلك مكونات طبخة، أو بجاوبك عن التوصيل والدوام. جرّب وحدة من الاقتراحات تحت 👇',
                  ),
                ),
                for (final m in chat.messages) _Bubble(message: m, onViewCart: widget.onViewCart),
                if (chat.sending) const _Typing(key: AssistantChatSheet.typingKey),
              ],
            ),
          ),
          _Starters(onTap: chat.sending ? null : _send),
          _InputBar(controller: _input, enabled: !chat.sending, onSend: _send),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({this.onReset});

  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.headerGradient),
            child: const Icon(Icons.auto_awesome, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('مساعد الطيبات الذكي ✨', style: AppTextStyles.h3),
                Text('سلال ذكية من المتوفر عنا وبأسعارنا الحقيقية',
                    style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
              ],
            ),
          ),
          if (onReset != null)
            IconButton(tooltip: 'محادثة جديدة', onPressed: onReset, icon: const Icon(Icons.refresh_rounded)),
          IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.close_rounded)),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.onViewCart});

  final ChatMessage message;
  final VoidCallback? onViewCart;

  @override
  Widget build(BuildContext context) {
    final mine = message.fromUser;
    final bubble = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? AppColors.primary : AppColors.surface,
        borderRadius: BorderRadiusDirectional.only(
          topStart: const Radius.circular(18),
          topEnd: const Radius.circular(18),
          bottomStart: Radius.circular(mine ? 4 : 18),
          bottomEnd: Radius.circular(mine ? 18 : 4),
        ),
        border: mine ? null : Border.all(color: message.isError ? AppColors.accent.withValues(alpha: 0.4) : AppColors.border),
      ),
      child: Text(message.text, style: AppTextStyles.body.copyWith(color: mine ? Colors.white : AppColors.textPrimary, height: 1.5)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
            child: bubble,
          ),
          if (message.bundle != null) SmartBundleCard(bundle: message.bundle!, onViewCart: onViewCart),
        ],
      ),
    );
  }
}

class _Typing extends StatelessWidget {
  const _Typing({super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent)),
            const SizedBox(width: 8),
            Text('عم بجهزلك...', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _Starters extends StatelessWidget {
  const _Starters({required this.onTap});

  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        itemCount: assistantStarters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final text = assistantStarters[i];
          return ActionChip(
            label: Text(text, style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
            backgroundColor: AppColors.surface,
            side: const BorderSide(color: AppColors.primaryLight),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            onPressed: onTap == null ? null : () => onTap!(text),
          );
        },
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({required this.controller, required this.enabled, required this.onSend});

  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onSend;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: AssistantChatSheet.inputKey,
                controller: controller,
                textInputAction: TextInputAction.send,
                minLines: 1,
                maxLines: 3,
                maxLength: 500,
                onSubmitted: enabled ? onSend : null,
                decoration: InputDecoration(
                  hintText: 'اكتب طلبك… مثلاً: سلة فطور بـ 5 دنانير',
                  counterText: '',
                  filled: true,
                  fillColor: AppColors.surface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: AppColors.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: AppColors.border)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: AssistantChatSheet.sendKey,
              onPressed: enabled ? () => onSend(controller.text) : null,
              style: IconButton.styleFrom(backgroundColor: AppColors.accent, fixedSize: const Size(48, 48)),
              icon: const Icon(Icons.send_rounded, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
