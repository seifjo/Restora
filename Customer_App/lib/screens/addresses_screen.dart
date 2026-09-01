import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:geocoding/geocoding.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/services/address_service.dart';
import 'package:restora_customer/services/permissions_service.dart';
import 'package:restora_customer/utils/app_errors.dart';

class AddressesScreen extends StatefulWidget {
  const AddressesScreen({super.key});

  @override
  State<AddressesScreen> createState() => _AddressesScreenState();
}

class _AddressesScreenState extends State<AddressesScreen> {
  final _service = AddressService();
  final _permissions = PermissionsService();
  List<CustomerAddress> _addresses = [];
  bool _loading = true;
  bool _locating = false;
  double? _draftLat;
  double? _draftLng;

  final _label = TextEditingController();
  final _line = TextEditingController();
  final _city = TextEditingController();
  final _instructions = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _label.dispose();
    _line.dispose();
    _city.dispose();
    _instructions.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final list = await _service.fetchAddresses();
    if (mounted) {
      setState(() {
        _addresses = list;
        _loading = false;
      });
    }
  }

  Future<void> _useMyLocation(StateSetter sheetSetState) async {
    final l10n = AppLocalizations.of(context);
    sheetSetState(() => _locating = true);
    try {
      var access = await _permissions.checkLocationAccess();

      if (access == LocationAccess.deniedForever) {
        if (!mounted) return;
        final open = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.t('Location blocked', 'الموقع محظور')),
            content: Text(l10n.t(
              'Enable location for Restora in your device settings to use this feature.',
              'فعّل الموقع لريستورا من إعدادات الجهاز عشان تستخدم الميزة دي.',
            )),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.t('Open settings', 'فتح الإعدادات')),
              ),
            ],
          ),
        );
        if (open == true) await openAppSettings();
        return;
      }

      if (access == LocationAccess.serviceDisabled) {
        if (mounted) {
          AppToast.info(
            context,
            l10n.t(
              'Turn on location services on your device.',
              'فعّل خدمات الموقع على جهازك.',
            ),
          );
        }
        return;
      }

      if (access == LocationAccess.denied) {
        access = await _permissions.requestLocationAccess();
        if (access != LocationAccess.granted) {
          if (mounted) {
            AppToast.info(
              context,
              l10n.t(
                'Location permission is required to save your address.',
                'محتاجين إذن الموقع عشان نحفظ عنوانك.',
              ),
            );
          }
          return;
        }
      }

      final pos = await _permissions.getCurrentPosition();
      if (pos == null) {
        if (mounted) {
          AppToast.error(
            context,
            l10n.t(
              'Location permission denied or unavailable.',
              'الموقع مش متاح أو مرفوض.',
            ),
          );
        }
        return;
      }
      _draftLat = pos.latitude;
      _draftLng = pos.longitude;

      try {
        final places = await placemarkFromCoordinates(pos.latitude, pos.longitude);
        if (places.isNotEmpty) {
          final p = places.first;
          final street = [p.street, p.subThoroughfare].whereType<String>().join(' ').trim();
          if (street.isNotEmpty) _line.text = street;
          final city = p.locality ?? p.subAdministrativeArea ?? p.administrativeArea;
          if (city != null && city.isNotEmpty) _city.text = city;
        }
      } catch (_) {
        _line.text = '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
      }
      if (_label.text.trim().isEmpty) _label.text = l10n.t('My location', 'موقعي');
    } finally {
      sheetSetState(() => _locating = false);
    }
  }

  Future<void> _showEditor({CustomerAddress? existing}) async {
    final l10n = AppLocalizations.of(context);
    _label.text = existing?.label ?? '';
    _line.text = existing?.addressLine ?? '';
    _city.text = existing?.city ?? '';
    _instructions.text = existing?.instructions ?? '';
    _draftLat = existing?.latitude;
    _draftLng = existing?.longitude;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kLightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, sheetSetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                existing == null ? l10n.addAddress : l10n.edit,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _locating ? null : () => _useMyLocation(sheetSetState),
                icon: _locating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_rounded),
                label: Text(_locating ? l10n.locating : l10n.useMyLocation),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _label,
                decoration: InputDecoration(labelText: l10n.labelHomeWork),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _line,
                decoration: InputDecoration(labelText: l10n.streetAddress),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _city,
                decoration: InputDecoration(labelText: l10n.city),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _instructions,
                decoration: InputDecoration(
                  labelText: l10n.t('Delivery instructions', 'تعليمات التوصيل'),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(existing == null ? l10n.save : l10n.save),
              ),
            ],
          ),
        ),
      ),
    );

    if (ok != true || _line.text.trim().isEmpty) return;

    try {
      if (existing == null) {
        await _service.addAddress(
          label: _label.text.trim().isEmpty ? 'Home' : _label.text.trim(),
          addressLine: _line.text.trim(),
          city: _city.text.trim().isEmpty ? null : _city.text.trim(),
          instructions: _instructions.text.trim().isEmpty
              ? null
              : _instructions.text.trim(),
          latitude: _draftLat,
          longitude: _draftLng,
          isDefault: _addresses.isEmpty,
        );
      } else {
        await _service.updateAddress(
          id: existing.id,
          label: _label.text.trim().isEmpty ? 'Home' : _label.text.trim(),
          addressLine: _line.text.trim(),
          city: _city.text.trim().isEmpty ? null : _city.text.trim(),
          instructions: _instructions.text.trim().isEmpty
              ? null
              : _instructions.text.trim(),
          latitude: _draftLat,
          longitude: _draftLng,
        );
      }
      await _reload();
    } catch (e) {
      if (mounted) {
        AppToast.error(context, friendlyAppError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.savedAddresses)),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kPrimaryColor,
        onPressed: () => _showEditor(),
        icon: const Icon(Icons.add),
        label: Text(l10n.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _addresses.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.location_off_outlined,
                          size: 64, color: kTextSecondary.withValues(alpha: 0.5)),
                      const SizedBox(height: 16),
                      Text(l10n.t('No saved addresses', 'مفيش عناوين محفوظة')),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => _showEditor(),
                        child: Text(l10n.addAddress),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                  itemCount: _addresses.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final a = _addresses[i];
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          a.isDefault
                              ? Icons.home_rounded
                              : Icons.location_on_outlined,
                          color: kPrimaryColor,
                        ),
                        title: Text(a.label,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.display),
                            if (a.latitude != null && a.longitude != null)
                              Text(
                                l10n.t('GPS saved', 'الموقع محفوظ'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: kAccentGreen,
                                ),
                              ),
                          ],
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) async {
                            try {
                              if (action == 'default') {
                                await _service.setDefault(a.id);
                              } else if (action == 'edit') {
                                await _showEditor(existing: a);
                                return;
                              } else if (action == 'delete') {
                                await _service.deleteAddress(a.id);
                              }
                              await _reload();
                            } catch (e) {
                              if (context.mounted) {
                                AppToast.error(context, friendlyAppError(e));
                              }
                            }
                          },
                          itemBuilder: (_) => [
                            if (!a.isDefault)
                              PopupMenuItem(
                                value: 'default',
                                child: Text(l10n.t('Set as default', 'تعيين كافتراضي')),
                              ),
                            PopupMenuItem(value: 'edit', child: Text(l10n.edit)),
                            PopupMenuItem(value: 'delete', child: Text(l10n.delete)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
