/// Kitchen / staff chat panel for messaging the assigned driver.
library;

import 'package:flutter/material.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/platform/restaurant_driver_chat_service.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RestaurantDriverChatPanel extends StatefulWidget {
  const RestaurantDriverChatPanel({
    super.key,
    required this.orderId,
    required this.staffUserId,
  });

  final String orderId;
  final String staffUserId;

  @override
  State<RestaurantDriverChatPanel> createState() =>
      _RestaurantDriverChatPanelState();
}

class _RestaurantDriverChatPanelState extends State<RestaurantDriverChatPanel> {
  final _chat = RestaurantDriverChatService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<RestaurantDriverChatMessage> _messages = [];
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
      final data = await _chat.loadForStaff(
        orderId: widget.orderId,
        staffUserId: widget.staffUserId,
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
      await _chat.sendAsStaff(
        orderId: widget.orderId,
        staffUserId: widget.staffUserId,
        body: text,
      );
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send: $e')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Chat with driver',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 180,
          decoration: BoxDecoration(
            color: AppTheme.elevatedBg,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: AppTheme.inputBg),
          ),
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _messages.isEmpty
                  ? const Center(
                      child: Text(
                        'Message your driver about this order',
                        style: TextStyle(color: AppTheme.textTertiary),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(10),
                      itemCount: _messages.length,
                      itemBuilder: (_, i) => _bubble(_messages[i]),
                    ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: 'Type a message…',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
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
    );
  }

  Widget _bubble(RestaurantDriverChatMessage m) {
    final mine = m.isMineForStaff(widget.staffUserId);
    final time = DateFormat('HH:mm').format(m.createdAt.toLocal());
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 260),
        decoration: BoxDecoration(
          color: mine ? AppTheme.primaryColor : AppTheme.surfaceBg,
          borderRadius: BorderRadius.circular(12),
          border: mine ? null : Border.all(color: AppTheme.inputBg),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              m.body,
              style: TextStyle(
                color: mine ? Colors.white : AppTheme.textPrimary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: TextStyle(
                fontSize: 10,
                color: mine ? Colors.white70 : AppTheme.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
