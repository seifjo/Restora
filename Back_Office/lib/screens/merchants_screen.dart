import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../widgets/record_browser.dart';
import '../widgets/record_fields.dart';
import '../widgets/ui.dart';
import 'record_details.dart';

class MerchantsScreen extends StatefulWidget {
  const MerchantsScreen({super.key});

  @override
  State<MerchantsScreen> createState() => _MerchantsScreenState();
}

class _MerchantsScreenState extends State<MerchantsScreen> {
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
      title: 'Merchants',
      emptyMessage: 'No merchant matches this search.',
      loader: (offset, limit) => BocService.instance.merchants(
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
              hintText: 'Name, phone, email or merchant ID',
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
              'active': 'Active',
              'inactive': 'Inactive',
              'suspended': 'Suspended',
            },
            onChanged: (v) {
              setState(() => _status = v);
              _apply();
            },
          ),
        ),
      ],
      onOpen: (row) => openMerchant(
        context,
        row['id'] as String,
        row['name'] as String? ?? 'Merchant',
      ),
      columns: [
        RecordColumn(
          label: 'MERCHANT ID',
          width: 200,
          build: (row) => IdCell(row['id'] as String?, full: true),
        ),
        RecordColumn(
          label: 'MERCHANT',
          flex: 3,
          build: (row) => StackedCell(
            row['name'] as String?,
            row['address'] as String?,
          ),
        ),
        RecordColumn(
          label: 'CONTACT',
          flex: 2,
          build: (row) => StackedCell(
            row['phone'] as String?,
            row['email'] as String?,
          ),
        ),
        RecordColumn(
          label: 'STATUS',
          width: 110,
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
          label: 'REVENUE',
          width: 120,
          build: (row) => StackedCell(
            formatMoney(row['revenue'] as num?),
            row['currency'] as String?,
          ),
        ),
        RecordColumn(
          label: 'RIDERS',
          width: 90,
          build: (row) => TextCell(row['rider_count']),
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
