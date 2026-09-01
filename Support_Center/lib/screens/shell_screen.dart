import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../models.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'case_detail_screen.dart';
import 'case_search_screen.dart';
import 'my_case_screen.dart';
import 'my_message_screen.dart';
import 'settings_screen.dart';
import 'workbench_screen.dart';
import 'workspace_tabs.dart';

/// Sections in the navigation rail. Each opens as a permanent workspace tab.
enum ConsoleSection {
  workbench('workbench', 'Workbench', Icons.desktop_windows_outlined),
  caseSearch('case_search', 'Case Search', Icons.manage_search_rounded),
  myCase('my_case', 'My Case', Icons.assignment_outlined),
  myMessage('my_message', 'My Message', Icons.notifications_none_rounded),
  settings('settings', 'Settings', Icons.settings_outlined);

  const ConsoleSection(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  final _tabs = WorkspaceTabsController();

  SupportBootstrap? _boot;
  String? _error;
  bool _loading = true;
  Timer? _presenceTimer;
  Timer? _healthTimer;
  bool _socketUp = true;
  int _unreadMessages = 0;

  /// A case tab belongs to no rail item, so the rail keeps showing the section
  /// the agent opened the case from instead of clearing the highlight.
  ConsoleSection? _lastSection;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    _healthTimer?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final boot = await SupportService.instance.bootstrap();
      if (!mounted) return;

      // An authenticated user who is not in support_agents has no `me`.
      if (boot.me.id.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'This account is not registered as a support agent. '
              'Ask a support manager to invite your email address.';
        });
        return;
      }

      setState(() {
        _boot = boot;
        _loading = false;
      });

      _openSection(ConsoleSection.workbench);

      // Mark online, then keep last_seen_at fresh so supervisor views are
      // accurate even if the tab stays open for hours.
      await _safeSetPresence('online');
      _presenceTimer?.cancel();
      _presenceTimer = Timer.periodic(
        const Duration(minutes: 2),
        (_) => _safeSetPresence(_boot?.me.presence ?? 'online'),
      );

      // The connection lamp has to mean something, so it reads the actual
      // realtime socket rather than assuming the last request succeeded.
      _healthTimer?.cancel();
      _healthTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        final up = _isSocketUp();
        if (up != _socketUp && mounted) setState(() => _socketUp = up);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  bool _isSocketUp() {
    try {
      return Supabase.instance.client.realtime.isConnected;
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeSetPresence(String presence) async {
    try {
      await SupportService.instance.setPresence(presence);
    } catch (_) {
      // Presence is cosmetic — never surface a failure for it.
    }
  }

  void _updateMe({String? presence, int? maxChats}) {
    final boot = _boot;
    if (boot == null) return;
    setState(() {
      _boot = SupportBootstrap(
        me: SupportAgent(
          id: boot.me.id,
          name: boot.me.name,
          email: boot.me.email,
          role: boot.me.role,
          presence: presence ?? boot.me.presence,
          maxConcurrentChats: maxChats ?? boot.me.maxConcurrentChats,
          isSupervisor: boot.me.isSupervisor,
          isManager: boot.me.isManager,
          activeChats: boot.me.activeChats,
        ),
        queues: boot.queues,
        quickReplies: boot.quickReplies,
        categories: boot.categories,
        agents: boot.agents,
      );
    });
  }

  Future<void> _changePresence(String presence) async {
    await _safeSetPresence(presence);
    if (!mounted) return;
    _updateMe(presence: presence);
  }

  Future<void> _changeMaxChats(int value) async {
    try {
      await SupportService.instance.setMaxConcurrentChats(value);
      if (!mounted) return;
      _updateMe(maxChats: value);
    } catch (e) {
      if (!mounted) return;
      showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _signOut() async {
    _presenceTimer?.cancel();
    _healthTimer?.cancel();
    try {
      await SupportService.instance.signOut();
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tabs
  // -------------------------------------------------------------------------
  void _openSection(ConsoleSection section) {
    _lastSection = section;

    if (_tabs.has(section.id)) {
      _tabs.activate(section.id);
      return;
    }

    final boot = _boot!;
    _tabs.open(
      WorkspaceTab(
        id: section.id,
        title: section.label,
        closable: false,
        child: switch (section) {
          ConsoleSection.workbench => WorkbenchScreen(boot: boot),
          ConsoleSection.caseSearch => CaseSearchScreen(
              boot: boot,
              onOpenCase: (row) => _openCase(row.id, row.reference),
            ),
          ConsoleSection.myCase => MyCaseScreen(
              onOpenCase: (row) => _openCase(row.id, row.reference),
            ),
          ConsoleSection.myMessage => MyMessageScreen(
              onOpenConversation: _openCase,
              onUnreadChanged: (n) {
                if (mounted) setState(() => _unreadMessages = n);
              },
            ),
          ConsoleSection.settings => SettingsScreen(
              boot: boot,
              onPresenceChanged: _changePresence,
              onMaxChatsChanged: (n) => _updateMe(maxChats: n),
            ),
        },
      ),
    );
  }

  void _openCase(String conversationId, String? reference) {
    _tabs.open(
      WorkspaceTab(
        id: 'case:$conversationId',
        title: reference == null || reference.isEmpty
            ? 'Case'
            : reference,
        child: CaseDetailScreen(
          conversationId: conversationId,
          boot: _boot!,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
      );
    }

    if (_error != null) return _errorScaffold();

    final boot = _boot!;

    return Scaffold(
      body: Column(
        children: [
          _TopBar(
            agent: boot.me,
            socketUp: _socketUp,
            onPresenceChanged: _changePresence,
            onMaxChatsChanged: _changeMaxChats,
            onSignOut: _signOut,
          ),
          Expanded(
            child: Row(
              children: [
                AnimatedBuilder(
                  animation: _tabs,
                  // The active section is read inside the builder, not captured
                  // from the enclosing build: the tab controller notifies
                  // without a setState, so anything captured outside would
                  // leave the highlight stuck on the first section.
                  builder: (context, _) => _NavRail(
                    active: _sectionOf(_tabs.activeId) ?? _lastSection,
                    messageBadge: _unreadMessages,
                    onSelect: _openSection,
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      WorkspaceTabBar(controller: _tabs),
                      Expanded(child: WorkspaceTabView(controller: _tabs)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Which rail item the active tab belongs to. Case tabs keep the rail on the
  /// section the agent came from rather than clearing the highlight.
  ConsoleSection? _sectionOf(String? tabId) {
    if (tabId == null) return null;
    for (final section in ConsoleSection.values) {
      if (section.id == tabId) return section;
    }
    return null;
  }

  Widget _errorScaffold() {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_person_outlined,
                    size: 40,
                    color: AppTheme.warning,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      height: 1.5,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Retry'),
                      ),
                      const SizedBox(width: 10),
                      TextButton(
                        onPressed: _signOut,
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top bar
// ---------------------------------------------------------------------------
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.agent,
    required this.socketUp,
    required this.onPresenceChanged,
    required this.onMaxChatsChanged,
    required this.onSignOut,
  });

  final SupportAgent agent;
  final bool socketUp;
  final ValueChanged<String> onPresenceChanged;
  final ValueChanged<int> onMaxChatsChanged;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      color: AppTheme.chrome,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          const Icon(
            Icons.headset_mic_rounded,
            color: AppTheme.primary,
            size: 18,
          ),
          const SizedBox(width: 8),
          Text(
            appName,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppTheme.chromeText,
            ),
          ),
          const SizedBox(width: 18),
          _ChromeChip(
            icon: socketUp
                ? Icons.wifi_rounded
                : Icons.wifi_off_rounded,
            label: socketUp ? 'Connected' : 'Reconnecting',
            color: socketUp ? AppTheme.primary : AppTheme.warning,
          ),
          const SizedBox(width: 8),
          // The number of chats routed to this agent, against their own cap.
          PopupMenuButton<int>(
            tooltip: 'Chats you will accept at once',
            onSelected: onMaxChatsChanged,
            itemBuilder: (_) => [
              for (final n in const [1, 2, 3, 4, 5, 6, 8, 10, 12])
                PopupMenuItem(value: n, child: Text('Accept up to $n')),
            ],
            child: _ChromeChip(
              icon: Icons.forum_outlined,
              label: '${agent.activeChats} / ${agent.maxConcurrentChats} chats',
              color: agent.activeChats >= agent.maxConcurrentChats
                  ? AppTheme.warning
                  : AppTheme.chromeTextDim,
              trailing: Icons.expand_more_rounded,
            ),
          ),
          if (backOfficeUrl.isNotEmpty) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: () async {
                final uri = Uri.parse(backOfficeUrl);
                final ok = await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                  webOnlyWindowName: '_blank',
                );
                if (!context.mounted || ok) return;
                showToast(
                  context,
                  'Back Office is not running. In a second terminal run: '
                  'cd Back_Office && flutter run -d chrome --web-port 6729',
                  isError: true,
                );
              },
              child: const _ChromeChip(
                icon: Icons.storage_rounded,
                label: 'Back Office',
                color: AppTheme.chromeText,
                trailing: Icons.open_in_new_rounded,
              ),
            ),
          ],
          const Spacer(),
          PopupMenuButton<String>(
            tooltip: 'Change availability',
            onSelected: onPresenceChanged,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'online', child: Text('Online')),
              PopupMenuItem(value: 'busy', child: Text('Busy')),
              PopupMenuItem(value: 'away', child: Text('Away')),
              PopupMenuItem(value: 'offline', child: Text('Offline')),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppTheme.chromeAlt,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  PresenceDot(presence: agent.presence),
                  const SizedBox(width: 7),
                  Text(
                    agent.presence[0].toUpperCase() +
                        agent.presence.substring(1),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.chromeText,
                    ),
                  ),
                  const Icon(
                    Icons.expand_more_rounded,
                    size: 15,
                    color: AppTheme.chromeTextDim,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                agent.name,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.chromeText,
                ),
              ),
              Text(
                agent.roleLabel,
                style: const TextStyle(
                  color: AppTheme.chromeTextDim,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Sign out',
            onPressed: onSignOut,
            iconSize: 17,
            color: AppTheme.chromeTextDim,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
    );
  }
}

class _ChromeChip extends StatelessWidget {
  const _ChromeChip({
    required this.icon,
    required this.label,
    required this.color,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final Color color;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.chromeAlt,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color == AppTheme.chromeTextDim
                  ? AppTheme.chromeText
                  : color,
            ),
          ),
          if (trailing != null)
            Icon(trailing, size: 14, color: AppTheme.chromeTextDim),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Navigation rail
// ---------------------------------------------------------------------------
class _NavRail extends StatelessWidget {
  const _NavRail({
    required this.active,
    required this.messageBadge,
    required this.onSelect,
  });

  final ConsoleSection? active;
  final int messageBadge;
  final ValueChanged<ConsoleSection> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 186,
      color: AppTheme.chrome,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 16, bottom: 8),
            child: Text(
              'WORKSPACE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: AppTheme.chromeTextDim,
              ),
            ),
          ),
          for (final section in ConsoleSection.values)
            if (section != ConsoleSection.settings)
              _NavButton(
                section: section,
                selected: active == section,
                badge: section == ConsoleSection.myMessage
                    ? messageBadge
                    : 0,
                onTap: () => onSelect(section),
              ),
          const Spacer(),
          _NavButton(
            section: ConsoleSection.settings,
            selected: active == ConsoleSection.settings,
            onTap: () => onSelect(ConsoleSection.settings),
          ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.section,
    required this.selected,
    required this.onTap,
    this.badge = 0,
  });

  final ConsoleSection section;
  final bool selected;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : AppTheme.chromeTextDim;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 10, right: 10),
          decoration: BoxDecoration(
            // Selection reads as a filled green bar rather than a tinted icon,
            // so it is obvious at a glance which page is open.
            color: selected ? AppTheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Row(
            children: [
              Icon(section.icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  section.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              if (badge > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : AppTheme.danger,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$badge',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? AppTheme.primary : Colors.white,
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
