import 'package:flutter/material.dart';

import '../config.dart';
import '../theme.dart';
import 'ui.dart';

/// Formats a database column name for display.
String fieldLabel(String key) {
  return key
      .split('_')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

/// Short UUID for dense tables; full value stays in the detail panel.
String shortId(String? id) {
  if (id == null || id.isEmpty) return '—';
  if (id.length <= 20) return id;
  return '${id.substring(0, 8)}…${id.substring(id.length - 4)}';
}

String formatFieldValue(Object? value) {
  if (value == null) return '—';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is DateTime) return formatDateTime(value);
  final text = '$value';
  if (text.isEmpty) return '—';
  final parsed = DateTime.tryParse(text);
  if (parsed != null && text.contains('-') && text.contains(':')) {
    return formatDateTime(parsed);
  }
  if (parsed != null && text.length >= 10 && text[4] == '-') {
    return formatDate(parsed);
  }
  return text;
}

bool _isScalarField(Object? value) =>
    value == null ||
    value is String ||
    value is num ||
    value is bool;

/// Renders every scalar column from a database row as label/value pairs.
class RecordFields extends StatelessWidget {
  const RecordFields({
    super.key,
    required this.data,
    this.leadingKeys = const [],
    this.excludeKeys = const {},
  });

  final Map<String, dynamic> data;
  final List<String> leadingKeys;
  final Set<String> excludeKeys;

  static const _skip = {
    'metadata',
    'settings',
    'permissions',
    'password_hash',
  };

  @override
  Widget build(BuildContext context) {
    final keys = <String>{};
    for (final k in leadingKeys) {
      if (data.containsKey(k)) keys.add(k);
    }
    for (final k in data.keys) {
      if (_skip.contains(k) || excludeKeys.contains(k)) continue;
      if (_isScalarField(data[k])) keys.add(k);
    }

    final ordered = [
      ...leadingKeys.where(keys.contains),
      ...keys.where((k) => !leadingKeys.contains(k)).toList()..sort(),
    ];

    return Column(
      children: [
        for (final key in ordered)
          KeyValue(
            fieldLabel(key),
            null,
            valueWidget: _valueFor(key, data[key]),
          ),
      ],
    );
  }

  Widget _valueFor(String key, Object? value) {
    final text = formatFieldValue(value);
    final isId = key == 'id' || key.endsWith('_id');
    return SelectableText(
      text,
      style: TextStyle(
        fontSize: 13,
        fontFamily: isId ? 'monospace' : null,
        color: isId ? BocTheme.primary : BocTheme.text,
      ),
    );
  }
}

/// Monospace ID cell for list tables.
class IdCell extends StatelessWidget {
  const IdCell(this.id, {super.key, this.full = false});

  final String? id;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final text = id == null || id!.isEmpty ? '—' : (full ? id! : shortId(id));
    return Tooltip(
      message: id ?? '',
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11.5,
          fontFamily: 'monospace',
          color: BocTheme.primary,
        ),
      ),
    );
  }
}
