import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:master_system_dash/services/admin_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _admin = AdminService();
  PlatformStats? _stats;
  List<Map<String, dynamic>> _restaurantApps = [];
  List<Map<String, dynamic>> _driverApps = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stats = await _admin.fetchStats();
      final restaurantApps = await _admin.fetchRestaurantApplications();
      final driverApps = await _admin.fetchDriverApplications();
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _restaurantApps = restaurantApps;
        _driverApps = driverApps;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _reviewRestaurant(String id, String action) async {
    try {
      await _admin.reviewRestaurantApplication(
        applicationId: id,
        action: action,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restaurant application $action')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    }
  }

  Future<void> _reviewDriver(String id, String action) async {
    try {
      await _admin.reviewDriverApplication(applicationId: id, action: action);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Driver application $action')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    }
  }

  Future<void> _signOut() async {
    await Supabase.instance.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat.simpleCurrency();
    final stats = _stats;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Restora Master'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Restaurants'),
              Tab(text: 'Drivers'),
            ],
          ),
          actions: [
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
            IconButton(onPressed: _signOut, icon: const Icon(Icons.logout)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text('Error: $_error'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: TabBarView(
                      children: [
                        _ApplicationsTab(
                          stats: stats,
                          money: money,
                          applications: _restaurantApps,
                          emptyLabel: 'No pending restaurant applications',
                          onReview: _reviewRestaurant,
                          titleBuilder: (app) =>
                              app['restaurant_name'] as String? ?? '',
                          subtitleBuilder: (app) =>
                              '${app['owner_name']} · ${app['email']}',
                        ),
                        _ApplicationsTab(
                          stats: stats,
                          money: money,
                          applications: _driverApps,
                          emptyLabel: 'No pending driver applications',
                          onReview: _reviewDriver,
                          titleBuilder: (app) =>
                              app['full_name'] as String? ?? '',
                          subtitleBuilder: (app) =>
                              '${app['phone'] ?? ''} · ${app['email'] ?? ''}',
                          showDriverPending: true,
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}

class _ApplicationsTab extends StatelessWidget {
  const _ApplicationsTab({
    required this.stats,
    required this.money,
    required this.applications,
    required this.emptyLabel,
    required this.onReview,
    required this.titleBuilder,
    required this.subtitleBuilder,
    this.showDriverPending = false,
  });

  final PlatformStats? stats;
  final NumberFormat money;
  final List<Map<String, dynamic>> applications;
  final String emptyLabel;
  final Future<void> Function(String id, String action) onReview;
  final String Function(Map<String, dynamic> app) titleBuilder;
  final String Function(Map<String, dynamic> app) subtitleBuilder;
  final bool showDriverPending;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (stats != null)
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _StatCard(
                label: 'Restaurants',
                value: '${stats!.restaurants}',
                icon: Icons.storefront,
              ),
              _StatCard(
                label: 'Orders today',
                value: '${stats!.ordersToday}',
                icon: Icons.receipt_long,
              ),
              _StatCard(
                label: 'Revenue today',
                value: money.format(stats!.revenueToday),
                icon: Icons.payments,
              ),
              _StatCard(
                label: 'Active drivers',
                value: '${stats!.activeDrivers}',
                icon: Icons.delivery_dining,
              ),
              _StatCard(
                label: 'Customers',
                value: '${stats!.customers}',
                icon: Icons.people,
              ),
              _StatCard(
                label: showDriverPending ? 'Pending drivers' : 'Pending restaurants',
                value: showDriverPending
                    ? '${stats!.pendingDriverApps}'
                    : '${stats!.pendingRestaurantApps}',
                icon: Icons.pending_actions,
              ),
            ],
          ),
        const SizedBox(height: 32),
        Text(
          showDriverPending ? 'Driver applications' : 'Restaurant applications',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        if (applications.isEmpty)
          Text(emptyLabel, style: const TextStyle(color: Colors.white54))
        else
          ...applications.map((app) {
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                title: Text(titleBuilder(app)),
                subtitle: Text(subtitleBuilder(app)),
                trailing: Wrap(
                  spacing: 8,
                  children: [
                    IconButton(
                      tooltip: 'Approve',
                      onPressed: () => onReview(app['id'] as String, 'approve'),
                      icon: const Icon(Icons.check_circle,
                          color: Colors.greenAccent),
                    ),
                    IconButton(
                      tooltip: 'Reject',
                      onPressed: () => onReview(app['id'] as String, 'reject'),
                      icon: const Icon(Icons.cancel, color: Colors.redAccent),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 180,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(label, style: const TextStyle(color: Colors.white54)),
            ],
          ),
        ),
      ),
    );
  }
}
