import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:intl/intl.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/order_chat_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OrderChatCard extends StatefulWidget {
  const OrderChatCard({
    super.key,
    required this.orderId,
    required this.customerId,
  });

  final String orderId;
  final String customerId;

  @override
  State<OrderChatCard> createState() => _OrderChatCardState();
}

class _OrderChatCardState extends State<OrderChatCard> {
  final _chat = OrderChatService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<ChatMessage> _messages = [];
  String? _threadId;
  bool _loading = true;
  bool _sending = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    if (_channel != null) {
      Supabase.instance.client.removeChannel(_channel!);
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _reload();
    final threadId = _threadId;
    if (threadId == null || threadId.isEmpty) return;
    _channel = _chat.subscribe(threadId: threadId, onNewMessage: _reload);
  }

  Future<void> _reload() async {
    try {
      final data = await _chat.load(
        orderId: widget.orderId,
        customerId: widget.customerId,
      );
      if (!mounted) return;
      setState(() {
        _threadId = data.threadId;
        _messages = data.messages;
        _loading = false;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _input.clear();
    try {
      await _chat.send(
        orderId: widget.orderId,
        customerId: widget.customerId,
        body: text,
      );
      await _reload();
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      AppToast.error(context, '${l10n.couldNotSend}: ${friendlyAppError(e)}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: kPrimaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.chat_bubble_outline, color: kPrimaryColor),
                ),
                const SizedBox(width: 10),
                Text(
                  l10n.t('Chat with driver', 'محادثة مع السائق'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 180,
              width: double.infinity,
              decoration: BoxDecoration(
                color: kLightScaffold,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorderLight),
              ),
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : _messages.isEmpty
                      ? Center(
                          child: Text(
                            l10n.t(
                              'Send a message to your driver',
                              'أرسل رسالة للسائق',
                            ),
                            style: const TextStyle(color: kTextSecondary),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(10),
                          itemCount: _messages.length,
                          itemBuilder: (_, i) => _bubble(_messages[i]),
                        ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: l10n.t('Type a message…', 'اكتب رسالة…'),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(ChatMessage m) {
    final mine = m.isMine;
    final time = DateFormat('HH:mm').format(m.createdAt.toLocal());
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 260),
        decoration: BoxDecoration(
          color: mine ? kPrimaryColor : kLightSurface,
          borderRadius: BorderRadius.circular(14),
          border: mine ? null : Border.all(color: kBorderLight),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              m.body,
              style: TextStyle(
                color: mine ? Colors.white : kTextPrimary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: TextStyle(
                fontSize: 10,
                color: mine ? Colors.white70 : kTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
