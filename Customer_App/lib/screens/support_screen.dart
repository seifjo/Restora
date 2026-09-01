import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/support_chat_screen.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/services/order_service.dart';
import 'package:restora_customer/services/support_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/widgets/app_state_view.dart';

/// Help & Support hub: start a new request or continue an existing one.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _support = SupportService();
  final _orders = OrderService();

  List<SupportConversation> _conversations = const [];
  List<CustomerOrder> _recentOrders = const [];
  bool _loading = true;
  bool _starting = false;
  String? _error;

  String? get _customerId => context.read<AuthService>().userId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final customerId = _customerId;
    if (customerId == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Orders are only used to populate the "related order" picker, so a
      // failure there must not block the support list.
      final conversations =
          await _support.listConversations(customerId: customerId);
      List<CustomerOrder> orders = const [];
      try {
        orders = await _orders.fetchMyOrders();
      } catch (_) {
        orders = const [];
      }
      if (!mounted) return;
      setState(() {
        _conversations = conversations;
        _recentOrders = orders.take(10).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  Future<void> _openConversation(String conversationId) async {
    final customerId = _customerId;
    if (customerId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SupportChatScreen(
          conversationId: conversationId,
          customerId: customerId,
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _startNewRequest() async {
    final customerId = _customerId;
    if (customerId == null || _starting) return;

    final l10n = AppLocalizations.of(context);
    final draft = await showModalBottomSheet<_SupportDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kLightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _NewRequestSheet(orders: _recentOrders, l10n: l10n),
    );
    if (draft == null || !mounted) return;

    setState(() => _starting = true);
    try {
      final conversationId = await _support.openConversation(
        customerId: customerId,
        subject: draft.topic.en,
        orderId: draft.orderId,
        categoryKey: draft.topic.key,
        firstMessage: draft.message,
      );
      if (!mounted) return;
      setState(() => _starting = false);
      if (conversationId.isEmpty) return;
      await _openConversation(conversationId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      AppToast.error(context, friendlyAppError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.helpSupport)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _starting ? null : _startNewRequest,
        backgroundColor: kPrimaryColor,
        icon: _starting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.support_agent_rounded, color: Colors.white),
        label: Text(
          l10n.t('New request', 'طلب جديد'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: _loading
          ? const AppStateView.loading()
          : _error != null
              ? AppStateView.error(message: _error!, onAction: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _conversations.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 40),
                            Icon(
                              Icons.support_agent_rounded,
                              size: 56,
                              color: kPrimaryColor.withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              l10n.t('How can we help?', 'إزاي نساعدك؟'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n.t(
                                'Start a request and a support agent will chat '
                                'with you about your order.',
                                'ابدأ طلب وموظف الدعم هيتكلم معاك بخصوص طلبك.',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: kTextSecondary),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                          itemCount: _conversations.length,
                          itemBuilder: (_, i) {
                            final c = _conversations[i];
                            return _ConversationTile(
                              conversation: c,
                              l10n: l10n,
                              onTap: () => _openConversation(c.id),
                            );
                          },
                        ),
                ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.l10n,
    required this.onTap,
  });

  final SupportConversation conversation;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final open = conversation.isOpen;
    final color = open ? kAccentGreen : kTextSecondary;
    final when = conversation.lastMessageAt ?? conversation.createdAt;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.support_agent_rounded, color: color, size: 21),
        ),
        title: Text(
          conversation.subject ?? l10n.t('Support request', 'طلب دعم'),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            if (conversation.lastMessage != null)
              Text(
                conversation.lastMessage!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: kTextSecondary),
              ),
            const SizedBox(height: 5),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    _statusLabel(conversation.status),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  DateFormat('d MMM, HH:mm').format(when.toLocal()),
                  style: const TextStyle(fontSize: 10.5, color: kTextSecondary),
                ),
              ],
            ),
          ],
        ),
        trailing: conversation.unread > 0
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: kAccentOrange,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${conversation.unread}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              )
            : const Icon(Icons.chevron_right_rounded, color: kTextSecondary),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
        'new' || 'waiting' => l10n.t('Waiting', 'في الانتظار'),
        'active' => l10n.t('Active', 'جارية'),
        'pending' => l10n.t('In progress', 'قيد المعالجة'),
        'resolved' => l10n.t('Resolved', 'تم الحل'),
        _ => l10n.t('Closed', 'مقفولة'),
      };
}

class _SupportDraft {
  const _SupportDraft({
    required this.topic,
    required this.message,
    this.orderId,
  });

  final SupportTopic topic;
  final String message;
  final String? orderId;
}

class _NewRequestSheet extends StatefulWidget {
  const _NewRequestSheet({required this.orders, required this.l10n});

  final List<CustomerOrder> orders;
  final AppLocalizations l10n;

  @override
  State<_NewRequestSheet> createState() => _NewRequestSheetState();
}

class _NewRequestSheetState extends State<_NewRequestSheet> {
  final _message = TextEditingController();
  SupportTopic? _topic;
  String? _orderId;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = widget.l10n;
    final topic = _topic;
    if (topic == null) {
      setState(() => _error = l10n.t('Choose an issue.', 'اختار المشكلة.'));
      return;
    }
    final message = _message.text.trim();
    if (message.length < 5) {
      setState(() => _error = l10n.t(
            'Describe the problem in a few words.',
            'اوصف المشكلة في كلمتين.',
          ));
      return;
    }
    Navigator.pop(
      context,
      _SupportDraft(topic: topic, message: message, orderId: _orderId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 22,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.t('What do you need help with?', 'محتاج مساعدة في إيه؟'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final topic in SupportTopic.all)
                  ChoiceChip(
                    label: Text(l10n.t(topic.en, topic.ar)),
                    selected: _topic?.key == topic.key,
                    onSelected: (_) => setState(() {
                      _topic = topic;
                      _error = null;
                    }),
                  ),
              ],
            ),
            if (widget.orders.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                l10n.t('Related order (optional)', 'الطلب المرتبط (اختياري)'),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: kTextSecondary,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _orderId,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(l10n.t('No specific order', 'مش مرتبط بطلب')),
                  ),
                  for (final o in widget.orders)
                    DropdownMenuItem(
                      value: o.id,
                      child: Text(
                        '${o.shortTag} · '
                        '${AppLocalizations.of(context).orderStatus(o.status)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _orderId = v),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _message,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: l10n.t(
                  'Tell us what happened…',
                  'قولنا إيه اللي حصل…',
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: Text(l10n.t('Start chat', 'ابدأ المحادثة')),
            ),
          ],
        ),
      ),
    );
  }
}
