/// Owner — customer app delivery profile settings.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/platform/delivery_profile_service.dart';
import 'package:isis_market/core/storage/image_upload_service.dart';

final deliveryProfileServiceProvider =
    Provider((_) => DeliveryProfileService());

final deliveryProfileProvider =
    FutureProvider.autoDispose<DeliveryProfile?>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! Authenticated) return null;
  return ref
      .read(deliveryProfileServiceProvider)
      .fetch(auth.restaurantId);
});

class DeliveryProfileScreen extends ConsumerStatefulWidget {
  const DeliveryProfileScreen({super.key});

  @override
  ConsumerState<DeliveryProfileScreen> createState() =>
      _DeliveryProfileScreenState();
}

class _DeliveryProfileScreenState extends ConsumerState<DeliveryProfileScreen> {
  final _descCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _minCtrl = TextEditingController();
  final _radiusCtrl = TextEditingController();
  String _status = 'open';
  bool _featured = false;
  bool _saving = false;
  bool _uploadingLogo = false;
  bool _uploadingCover = false;
  String? _logoUrl;
  String? _coverUrl;
  bool _fieldsLoaded = false;

  @override
  void dispose() {
    _descCtrl.dispose();
    _feeCtrl.dispose();
    _minCtrl.dispose();
    _radiusCtrl.dispose();
    super.dispose();
  }

  void _loadProfile(DeliveryProfile p) {
    _descCtrl.text = p.description ?? '';
    _feeCtrl.text = p.deliveryFee.toStringAsFixed(2);
    _minCtrl.text = p.minimumOrder.toStringAsFixed(2);
    _radiusCtrl.text = p.deliveryRadiusKm?.toStringAsFixed(1) ?? '';
    _status = p.availabilityStatus;
    _featured = p.isFeatured;
    _logoUrl = p.logo;
    _coverUrl = p.coverImage;
  }

  Future<void> _uploadLogo(DeliveryProfile base) async {
    setState(() => _uploadingLogo = true);
    try {
      final upload = ref.read(imageUploadServiceProvider);
      final picked = await upload.pickImage();
      if (picked == null) return;
      final url = await upload.uploadRestaurantLogo(
        restaurantId: base.id,
        bytes: picked.bytes,
        extension: picked.extension,
      );
      if (url == null) return;
      await ref.read(deliveryProfileServiceProvider).saveBranding(
            restaurantId: base.id,
            logo: url,
          );
      final updated = base.copyWith(logo: url);
      await ref.read(deliveryProfileServiceProvider).save(updated);
      ref.invalidate(deliveryProfileProvider);
      if (mounted) {
        setState(() => _logoUrl = url);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Logo uploaded')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Logo upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  Future<void> _uploadCover(DeliveryProfile base) async {
    setState(() => _uploadingCover = true);
    try {
      final upload = ref.read(imageUploadServiceProvider);
      final picked = await upload.pickImage();
      if (picked == null) return;
      final url = await upload.uploadRestaurantCover(
        restaurantId: base.id,
        bytes: picked.bytes,
        extension: picked.extension,
      );
      if (url == null) return;
      await ref.read(deliveryProfileServiceProvider).saveBranding(
            restaurantId: base.id,
            coverImage: url,
          );
      final updated = base.copyWith(coverImage: url);
      await ref.read(deliveryProfileServiceProvider).save(updated);
      ref.invalidate(deliveryProfileProvider);
      if (mounted) {
        setState(() => _coverUrl = url);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cover photo uploaded')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cover upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _save(DeliveryProfile base) async {
    setState(() => _saving = true);
    try {
      final updated = base.copyWith(
        description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        deliveryFee: double.tryParse(_feeCtrl.text) ?? base.deliveryFee,
        minimumOrder: double.tryParse(_minCtrl.text) ?? base.minimumOrder,
        deliveryRadiusKm: _radiusCtrl.text.trim().isEmpty
            ? null
            : double.tryParse(_radiusCtrl.text),
        availabilityStatus: _status,
        isFeatured: _featured,
      );
      await ref.read(deliveryProfileServiceProvider).save(updated);
      ref.invalidate(deliveryProfileProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Delivery profile saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(deliveryProfileProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (profile) {
          if (profile == null) {
            return const Center(child: Text('Restaurant not found'));
          }
          if (!_fieldsLoaded) {
            _loadProfile(profile);
            _fieldsLoaded = true;
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded,
                          color: AppTheme.textPrimary),
                      onPressed: () => context.go(AppRoutes.ownerSettings),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Customer app profile',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              )),
                          SizedBox(height: 4),
                          Text('How your restaurant appears in Restora Customer',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                color: AppTheme.textTertiary,
                              )),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    border: Border.all(color: AppTheme.borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Branding',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 88,
                                  height: 88,
                                  color: AppTheme.scaffoldBg,
                                  child: _logoUrl != null
                                      ? Image.network(
                                          _logoUrl!,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(Icons.storefront),
                                        )
                                      : const Icon(Icons.storefront,
                                          color: AppTheme.textTertiary),
                                ),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(
                                onPressed: _uploadingLogo
                                    ? null
                                    : () => _uploadLogo(profile),
                                child: _uploadingLogo
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Text('Logo'),
                              ),
                            ],
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    height: 120,
                                    color: AppTheme.scaffoldBg,
                                    child: _coverUrl != null
                                        ? Image.network(
                                            _coverUrl!,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                const Center(
                                                    child: Icon(
                                                        Icons.image_outlined)),
                                          )
                                        : const Center(
                                            child: Icon(Icons.image_outlined,
                                                color: AppTheme.textTertiary),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton(
                                  onPressed: _uploadingCover
                                      ? null
                                      : () => _uploadCover(profile),
                                  child: _uploadingCover
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : const Text('Cover photo'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        controller: _descCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Description (shown to customers)',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _feeCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Delivery fee',
                                prefixText: '\$ ',
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: TextField(
                              controller: _minCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Minimum order',
                                prefixText: '\$ ',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _radiusCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Delivery radius (km, optional)',
                        ),
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: _status,
                        decoration: const InputDecoration(
                          labelText: 'Availability',
                        ),
                        items: const [
                          DropdownMenuItem(value: 'open', child: Text('Open')),
                          DropdownMenuItem(value: 'busy', child: Text('Busy')),
                          DropdownMenuItem(
                              value: 'temporarily_unavailable',
                              child: Text('Temporarily unavailable')),
                          DropdownMenuItem(value: 'closed', child: Text('Closed')),
                        ],
                        onChanged: (v) => setState(() => _status = v ?? 'open'),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Featured on customer app'),
                        subtitle: const Text('Show in top rated / offers'),
                        value: _featured,
                        onChanged: (v) => setState(() => _featured = v),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _saving ? null : () => _save(profile),
                        child: _saving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Save delivery profile'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
