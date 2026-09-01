import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../widgets/record_browser.dart';
import '../widgets/record_fields.dart';
import '../widgets/ui.dart';
import 'record_details.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _browser = GlobalKey<RecordBrowserState>();
  final _search = TextEditingController();
  String? _status;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _apply() => _browser.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    return RecordBrowser(
      key: _browser,
      title: 'Customers',
      emptyMessage: 'No customer matches this search.',
      loader: (offset, limit) => BocService.instance.customers(
        search: _search.text.trim().isEmpty ? null : _search.text.trim(),
        status: _status,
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
              hintText: 'Name, email, phone or customer ID',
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
          width: 200,
          child: OptionDropdown(
            value: _status,
            options: const {
              'active': 'Active',
              'pending_verification': 'Pending verification',
              'suspended': 'Suspended',
              'blocked': 'Blocked',
            },
            onChanged: (v) {
              setState(() => _status = v);
              _apply();
            },
          ),
        ),
      ],
      onOpen: (row) => openCustomer(
        context,
        row['id'] as String,
        row['display_name'] as String? ?? 'Customer',
      ),
      columns: [
        RecordColumn(
          label: 'CUSTOMER ID',
          width: 200,
          build: (row) => IdCell(row['id'] as String?, full: true),
        ),
        RecordColumn(
          label: 'CUSTOMER',
          flex: 3,
          build: (row) => StackedCell(
            row['display_name'] as String?,
            row['email'] as String?,
          ),
        ),
        RecordColumn(
          label: 'PHONE',
          width: 140,
          build: (row) => TextCell(row['phone']),
        ),
        RecordColumn(
          label: 'VERIFIED',
          width: 100,
          build: (row) => TextCell(
            row['phone_verified_at'] == null ? 'No' : 'Yes',
          ),
        ),
        RecordColumn(
          label: 'STATUS',
          width: 120,
          build: (row) => Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(row['status'] as String?),
          ),
        ),
        RecordColumn(
          label: 'ORDERS',
          width: 90,
          build: (row) => TextCell(row['order_count'], bold: true),
        ),
        RecordColumn(
          label: 'SPENT',
          width: 110,
          build: (row) => TextCell(formatMoney(row['total_spent'] as num?)),
        ),
        RecordColumn(
          label: 'LAST ORDER',
          width: 130,
          build: (row) => DateCell(row['last_order_at']),
        ),
        RecordColumn(
          label: 'REGISTERED',
          width: 130,
          build: (row) => DateCell(row['created_at']),
        ),
      ],
    );
  }
}
