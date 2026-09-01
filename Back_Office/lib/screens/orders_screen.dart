import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../theme.dart';
import '../widgets/record_browser.dart';
import '../widgets/record_fields.dart';
import '../widgets/ui.dart';
import 'record_details.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final _browser = GlobalKey<RecordBrowserState>();
  final _search = TextEditingController();
  String? _status;
  DateTimeRange? _range;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _apply() => _browser.currentState?.reload();

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: _range,
    );
    if (picked == null) return;
    setState(() => _range = picked);
    _apply();
  }

  @override
  Widget build(BuildContext context) {
    return RecordBrowser(
      key: _browser,
      title: 'Orders',
      emptyMessage: 'No order matches these filters.',
      loader: (offset, limit) => BocService.instance.orders(
        search: _search.text.trim().isEmpty ? null : _search.text.trim(),
        status: _status,
        from: _range?.start,
        // The picker returns a day, and an order placed at 23:50 still belongs
        // to that day, so the upper bound is the start of the next one.
        to: _range == null
            ? null
            : DateTime(
                _range!.end.year,
                _range!.end.month,
                _range!.end.day,
              ).add(const Duration(days: 1)),
        offset: offset,
        limit: limit,
      ),
      filters: [
        LabeledField(
          label: 'Search',
          width: 300,
          child: TextField(
            controller: _search,
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              hintText: '12-digit reference, name or phone',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward, size: 18),
                onPressed: _apply,
              ),
            ),
          ),
        ),
        LabeledField(
          label: 'Status',
          width: 190,
          child: OptionDropdown(
            value: _status,
            options: const {
              'pending': 'Pending',
              'confirmed': 'Confirmed',
              'preparing': 'Preparing',
              'ready': 'Ready',
              'on_the_way': 'On the way',
              'delivered': 'Delivered',
              'cancelled': 'Cancelled',
            },
            onChanged: (v) {
              setState(() => _status = v);
              _apply();
            },
          ),
        ),
        LabeledField(
          label: 'Placed between',
          width: 250,
          child: SizedBox(
            height: 42,
            child: OutlinedButton.icon(
              onPressed: _pickRange,
              icon: const Icon(Icons.date_range, size: 18),
              label: Text(
                _range == null
                    ? 'Any time'
                    : '${formatDate(_range!.start)} – ${formatDate(_range!.end)}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        if (_range != null)
          LabeledField(
            label: '',
            width: 100,
            child: SizedBox(
              height: 42,
              child: OutlinedButton(
                onPressed: () {
                  setState(() => _range = null);
                  _apply();
                },
                child: const Text('Clear'),
              ),
            ),
          ),
      ],
      onOpen: (row) => openOrder(
        context,
        row['id'] as String,
        row['order_reference'] as String?,
      ),
      columns: [
        RecordColumn(
          label: 'ORDER ID',
          width: 200,
          build: (row) => IdCell(row['id'] as String?, full: true),
        ),
        RecordColumn(
          label: 'REFERENCE',
          width: 150,
          build: (row) => StackedCell(
            row['order_reference'] as String?,
            'No. ${row['order_number'] ?? '—'}',
          ),
        ),
        RecordColumn(
          label: 'CUSTOMER',
          flex: 3,
          build: (row) => StackedCell(
            row['customer_name'] as String?,
            shortId(row['customer_id'] as String?),
          ),
        ),
        RecordColumn(
          label: 'MERCHANT',
          flex: 2,
          build: (row) => StackedCell(
            row['restaurant_name'] as String?,
            shortId(row['restaurant_id'] as String?),
          ),
        ),
        RecordColumn(
          label: 'RIDER',
          flex: 2,
          build: (row) => StackedCell(
            row['rider_name'] as String?,
            shortId(row['rider_id'] as String?),
          ),
        ),
        RecordColumn(
          label: 'TOTAL',
          width: 100,
          build: (row) => TextCell(formatMoney(row['total'] as num?), bold: true),
        ),
        RecordColumn(
          label: 'STATUS',
          width: 130,
          build: (row) => Align(
            alignment: Alignment.centerLeft,
            child: row['awaiting_payment'] == true
                ? const StatusPill('unpaid', color: BocTheme.warning)
                : StatusPill(row['status'] as String?),
          ),
        ),
        RecordColumn(
          label: 'PLACED',
          width: 130,
          build: (row) => DateCell(row['created_at']),
        ),
      ],
    );
  }
}
