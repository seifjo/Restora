import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/record_fields.dart';
import '../widgets/ui.dart';
import 'detail_panel.dart';
import 'document_viewer.dart';

/// The four record panels live together because they cross-link: an order row
/// inside a customer opens the order panel, a rider row opens the rider panel.

Future<void> openCustomer(BuildContext context, String id, String name) {
  return showDetailPanel(
    context: context,
    title: name,
    subtitle: 'Customer · $id',
    loader: () => BocService.instance.customer(id),
    builder: (data, _) {
      final customer = asMap(data['customer']);
      final addresses = asList(data['addresses']);
      final orders = asList(data['orders']);
      final cases = asList(data['cases']);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: 'Account',
            trailing: StatusPill(customer['status'] as String?),
            child: RecordFields(
              data: customer,
              leadingKeys: const [
                'id',
                'display_name',
                'email',
                'phone',
                'status',
                'preferred_language',
                'phone_verified_at',
                'email_verified_at',
                'last_login_at',
                'created_at',
                'updated_at',
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Addresses (${addresses.length})',
            child: MiniTable(
              rows: addresses,
              emptyLabel: 'No saved addresses.',
              cells: (row) => [
                MiniText(row['label'] ?? row['title'], bold: true),
                MiniText(row['address_line'] ?? row['address']),
                MiniText(row['city']),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Recent orders (${orders.length})',
            child: MiniTable(
              rows: orders,
              emptyLabel: 'No orders yet.',
              onTap: (row) => openOrder(
                context,
                row['id'] as String,
                row['order_reference'] as String?,
              ),
              cells: (row) => [
                MiniText(row['order_reference'], bold: true),
                MiniText(row['restaurant_name']),
                MiniText(formatMoney(row['total'] as num?)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(row['status'] as String?),
                ),
                MiniText(formatDate(asDate(row['created_at']))),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Support cases (${cases.length})',
            child: MiniTable(
              rows: cases,
              emptyLabel: 'Never contacted support.',
              cells: (row) => [
                MiniText(row['subject'] ?? 'No subject', bold: true),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(row['status'] as String?),
                ),
                MiniText(formatDate(asDate(row['created_at']))),
              ],
            ),
          ),
        ],
      );
    },
  );
}

Future<void> openOrder(BuildContext context, String id, String? reference) {
  return showDetailPanel(
    context: context,
    title: reference == null || reference.isEmpty ? 'Order' : reference,
    subtitle: 'Order · $id',
    loader: () => BocService.instance.order(id),
    builder: (data, _) {
      final order = asMap(data['order']);
      final restaurant = asMap(data['restaurant']);
      final rider = asMap(data['rider']);
      final items = asList(data['items']);
      final payments = asList(data['payments']);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: 'Order',
            trailing: StatusPill(order['status'] as String?),
            child: RecordFields(
              data: order,
              leadingKeys: const [
                'id',
                'order_reference',
                'order_number',
                'status',
                'order_type',
                'awaiting_payment',
                'customer_id',
                'customer_name',
                'customer_phone',
                'restaurant_id',
                'rider_id',
                'subtotal',
                'delivery_fee',
                'tax_amount',
                'discount_amount',
                'total',
                'delivery_address',
                'notes',
                'created_at',
                'updated_at',
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Merchant',
            child: restaurant.isEmpty
                ? const Text('—', style: TextStyle(color: BocTheme.muted))
                : RecordFields(
                    data: restaurant,
                    leadingKeys: const [
                      'id',
                      'name',
                      'phone',
                      'address',
                      'email',
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Rider',
            child: rider.isEmpty
                ? const Text('Unassigned', style: TextStyle(color: BocTheme.muted))
                : RecordFields(
                    data: rider,
                    leadingKeys: const ['id', 'name', 'phone', 'status'],
                  ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Items (${items.length})',
            child: MiniTable(
              rows: items,
              emptyLabel: 'No line items recorded.',
              cells: (row) => [
                MiniText(row['product_name'] ?? row['name'], bold: true),
                MiniText('× ${row['quantity'] ?? 1}'),
                MiniText(formatMoney(row['unit_price'] as num?)),
                MiniText(formatMoney(
                  (row['line_total'] ?? row['total']) as num?,
                )),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Payments (${payments.length})',
            child: MiniTable(
              rows: payments,
              emptyLabel: 'No payment records.',
              cells: (row) => [
                MiniText(row['id'], mono: true),
                MiniText(row['provider'] ?? row['method'], bold: true),
                MiniText(formatMoney(row['amount'] as num?)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(row['status'] as String?),
                ),
                MiniText(formatDate(asDate(row['created_at']))),
              ],
            ),
          ),
        ],
      );
    },
  );
}

Future<void> openRider(BuildContext context, String id, String name) {
  return showDetailPanel(
    context: context,
    title: name,
    subtitle: 'Rider · $id',
    loader: () => BocService.instance.rider(id),
    builder: (data, reload) {
      final rider = asMap(data['rider']);
      final restaurant = asMap(data['restaurant']);
      final documents = asList(data['documents']);
      final orders = asList(data['orders']);
      final current = documents.where((d) => d['is_current'] == true).toList();
      final history = documents.where((d) => d['is_current'] != true).toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: 'Rider',
            trailing: StatusPill(rider['status'] as String?),
            child: RecordFields(
              data: rider,
              leadingKeys: const [
                'id',
                'name',
                'phone',
                'email',
                'status',
                'is_online',
                'online_at',
                'restaurant_id',
                'device_id',
                'auth_user_id',
                'average_rating',
                'rating_count',
                'total_deliveries',
                'assigned_at',
                'created_at',
                'updated_at',
              ],
            ),
          ),
          if (restaurant.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionCard(
              title: 'Assigned merchant',
              child: RecordFields(
                data: restaurant,
                leadingKeys: const ['id', 'name', 'phone', 'address'],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SectionCard(
            title: 'Documents',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A checklist of every kind, so gaps are as visible as uploads.
                for (final kind in DocumentKind.values)
                  _DocumentRow(
                    kind: kind,
                    document: current.firstWhere(
                      (d) => d['kind'] == kind.value,
                      orElse: () => const {},
                    ),
                    onChanged: reload,
                  ),
                if (history.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text(
                    'Superseded uploads (${history.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      color: BocTheme.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  MiniTable(
                    rows: history,
                    cells: (row) => [
                      MiniText(DocumentKind.labelFor(row['kind'] as String?)),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: StatusPill(row['status'] as String?),
                      ),
                      MiniText(formatDate(asDate(row['created_at']))),
                    ],
                    onTap: (row) => showDocumentViewer(
                      context,
                      documentId: row['id'] as String,
                      storagePath: row['storage_path'] as String,
                      title: DocumentKind.labelFor(row['kind'] as String?),
                      riderName: rider['name'] as String? ?? '',
                      status: row['status'] as String? ?? 'pending',
                      notes: row['review_notes'] as String?,
                      reviewable: false,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Recent deliveries (${orders.length})',
            child: MiniTable(
              rows: orders,
              emptyLabel: 'No orders assigned yet.',
              onTap: (row) => openOrder(
                context,
                row['id'] as String,
                row['order_reference'] as String?,
              ),
              cells: (row) => [
                MiniText(row['order_reference'], bold: true),
                MiniText(formatMoney(row['total'] as num?)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(row['status'] as String?),
                ),
                MiniText(formatDate(asDate(row['created_at']))),
              ],
            ),
          ),
        ],
      );
    },
  );
}

Future<void> openMerchant(BuildContext context, String id, String name) {
  return showDetailPanel(
    context: context,
    title: name,
    subtitle: 'Merchant · $id',
    loader: () => BocService.instance.merchant(id),
    builder: (data, _) {
      final merchant = asMap(data['merchant']);
      final riders = asList(data['riders']);
      final orders = asList(data['orders']);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: 'Merchant',
            trailing: StatusPill(merchant['status'] as String?),
            child: RecordFields(
              data: merchant,
              leadingKeys: const [
                'id',
                'name',
                'phone',
                'email',
                'address',
                'status',
                'currency',
                'tax_rate',
                'tax_label',
                'receipt_header',
                'receipt_footer',
                'order_number_start',
                'created_at',
                'updated_at',
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Riders (${riders.length})',
            child: MiniTable(
              rows: riders,
              emptyLabel: 'No riders attached.',
              onTap: (row) => openRider(
                context,
                row['id'] as String,
                row['name'] as String? ?? 'Rider',
              ),
              cells: (row) => [
                IdCell(row['id'] as String?, full: true),
                MiniText(row['name'], bold: true),
                MiniText(row['phone']),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(row['status'] as String?),
                ),
                MiniText(row['is_online'] == true ? 'Online' : 'Offline'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Recent orders (${orders.length})',
            child: MiniTable(
              rows: orders,
              emptyLabel: 'No orders yet.',
              onTap: (row) => openOrder(
                context,
                row['id'] as String,
                row['order_reference'] as String?,
              ),
              cells: (row) => [
                MiniText(row['order_reference'], bold: true),
                MiniText(formatMoney(row['total'] as num?)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(row['status'] as String?),
                ),
                MiniText(formatDate(asDate(row['created_at']))),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// One line of the rider document checklist: either an upload to review or a
/// gap to chase.
class _DocumentRow extends StatelessWidget {
  const _DocumentRow({
    required this.kind,
    required this.document,
    required this.onChanged,
  });

  final DocumentKind kind;
  final Map<String, dynamic> document;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final missing = document.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            missing ? Icons.remove_circle_outline : Icons.description_outlined,
            size: 18,
            color: missing ? BocTheme.muted : BocTheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kind.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  missing
                      ? 'Not uploaded'
                      : 'Uploaded ${timeAgo(asDate(document['created_at']))}'
                          '${document['document_number'] == null ? '' : ' · ${document['document_number']}'}',
                  style: const TextStyle(fontSize: 11.5, color: BocTheme.muted),
                ),
              ],
            ),
          ),
          if (!missing) ...[
            StatusPill(document['status'] as String?),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                await showDocumentViewer(
                  context,
                  documentId: document['id'] as String,
                  storagePath: document['storage_path'] as String,
                  title: kind.label,
                  riderName: '',
                  status: document['status'] as String? ?? 'pending',
                  notes: document['review_notes'] as String?,
                );
                onChanged();
              },
              child: const Text('Review'),
            ),
          ] else
            const StatusPill('missing', color: BocTheme.muted),
        ],
      ),
    );
  }
}
