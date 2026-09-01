/// In-app notifications for staff (Supabase notifications table).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.isRead,
    required this.createdAt,
    this.referenceId,
  });

  final String id;
  final String title;
  final String body;
  final String type;
  final bool isRead;
  final DateTime createdAt;
  final String? referenceId;

  factory AppNotification.fromRow(Map<String, dynamic> row) {
    return AppNotification(
      id: row['id'] as String,
      title: row['title'] as String? ?? '',
      body: row['body'] as String? ?? '',
      type: row['notification_type'] as String? ?? '',
      isRead: row['is_read'] as bool? ?? false,
      createdAt: DateTime.parse(row['created_at'] as String),
      referenceId: row['reference_id']?.toString(),
    );
  }
}

final staffNotificationsProvider =
    FutureProvider<List<AppNotification>>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! Authenticated) return [];
  if (!AppConfig.isSupabaseConfigured) return [];

  final client = Supabase.instance.client;
  if (client.auth.currentSession == null) return [];

  final rows = await client
      .from('notifications')
      .select()
      .eq('recipient_type', 'staff')
      .eq('recipient_id', auth.userId)
      .order('created_at', ascending: false)
      .limit(50);

  return (rows as List)
      .map((r) => AppNotification.fromRow(Map<String, dynamic>.from(r as Map)))
      .toList();
});

final unreadNotificationCountProvider = Provider<int>((ref) {
  final list = ref.watch(staffNotificationsProvider).valueOrNull ?? [];
  return list.where((n) => !n.isRead).length;
});

Future<void> markNotificationRead(String notificationId) async {
  if (!AppConfig.isSupabaseConfigured) return;
  final client = Supabase.instance.client;
  if (client.auth.currentSession == null) return;

  await client.from('notifications').update({
    'is_read': true,
    'read_at': DateTime.now().toUtc().toIso8601String(),
  }).eq('id', notificationId);
}
