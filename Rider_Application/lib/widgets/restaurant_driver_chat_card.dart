import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/services/restaurant_driver_chat_service.dart';
import 'package:restora_rider/widgets/live_dot.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RestaurantDriverChatCard extends StatefulWidget {
  const RestaurantDriverChatCard({
    super.key,
    required this.orderId,
    required this.riderId,
  });

  final String orderId;
  final String riderId;

  @override
  State<RestaurantDriverChatCard> createState() =>
      _RestaurantDriverChatCardState();
}

class _RestaurantDriverChatCardState extends State<RestaurantDriverChatCard> {
  final _chat = RestaurantDriverChatService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<RestaurantDriverChatMessage> _messages = [];
  String? _threadId;
  bool _loading = true;
  bool _sending = false;
  bool _fetching = false;
  RealtimeChannel? _channel;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    if (_channel != null) {
      Supabase.instance.client.removeChannel(_channel!);
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _reload();

    // The rider app runs without a Supabase auth session, so RLS hides
    // chat_messages from realtime. Poll to keep the thread live.
    _poll = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _reload(silent: true),
    );

    final threadId = _threadId;
    if (threadId == null || threadId.isEmpty) return;
    try {
      _channel = _chat.subscribe(
        threadId: threadId,
        onNewMessage: () => _reload(silent: true),
      );
    } catch (_) {}
  }

  /// Returns true when the incoming list differs from what is on screen.
  bool _hasChanged(List<RestaurantDriverChatMessage> incoming) {
    if (incoming.length != _messages.length) return true;
    if (incoming.isEmpty) return false;
    return incoming.last.id != _messages.last.id;
  }

  Future<void> _reload({bool silent = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final data = await _chat.load(
        orderId: widget.orderId,
        riderId: widget.riderId,
      );
      if (!mounted) return;

      final changed = _hasChanged(data.messages);
      if (!changed && silent) {
        _threadId = data.threadId;
        return;
      }

      setState(() {
        _threadId = data.threadId;
        _messages = data.messages;
        _loading = false;
      });

      if (changed) _scrollToBottom();
    } catch (_) {
      if (!mounted || silent) return;
      setState(() => _loading = false);
    } finally {
      _fetching = false;
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _input.clear();
    try {
      await _chat.send(
        orderId: widget.orderId,
        riderId: widget.riderId,
        body: text,
      );
      await _reload(silent: true);
    } catch (_) {
      if (!mounted) return;
      _input.text = text;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not send. Check your internet.')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.storefront_outlined, color: Color(0xFF2DD4BF)),
                const SizedBox(width: 8),
                const Text(
                  'Chat with restaurant',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const Spacer(),
                const LiveDot(),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 140,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : _messages.isEmpty
                      ? const Center(
                          child: Text(
                            'Message the restaurant about pickup or delivery',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white38),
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
                      hintText: 'Type a message…',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFF141418),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2DD4BF),
                  ),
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

  Widget _bubble(RestaurantDriverChatMessage m) {
    final mine = m.isMine;
    final time = DateFormat('HH:mm').format(m.createdAt.toLocal());
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 260),
        decoration: BoxDecoration(
          color: mine ? const Color(0xFF2DD4BF) : const Color(0xFF222228),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              m.body,
              style: TextStyle(
                height: 1.3,
                color: mine ? Colors.black87 : Colors.white,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: TextStyle(
                fontSize: 10,
                color: mine ? Colors.black54 : Colors.white38,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
