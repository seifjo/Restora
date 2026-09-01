import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/screens/addresses_screen.dart';
import 'package:restora_customer/screens/edit_profile_screen.dart';
import 'package:restora_customer/screens/favourites_screen.dart';
import 'package:restora_customer/screens/language_settings_screen.dart';
import 'package:restora_customer/screens/notification_settings_screen.dart';
import 'package:restora_customer/screens/saved_cards_screen.dart';
import 'package:restora_customer/screens/support_screen.dart';
import 'package:restora_customer/screens/vouchers_screen.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/services/favourites_service.dart';
import 'package:restora_customer/services/locale_service.dart';
import 'package:restora_customer/services/voucher_service.dart';
import 'package:restora_customer/widgets/require_phone.dart';
import 'package:restora_customer/widgets/voucher_card.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _vouchers = VoucherService();

  Map<String, dynamic>? _profile;
  List<CustomerVoucher> _voucherList = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthService>();
    final profile = await auth.fetchProfile();

    // Vouchers are supporting detail — the profile must still render if the
    // call fails.
    List<CustomerVoucher> vouchers = const [];
    try {
      vouchers = await _vouchers.fetchVouchers();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _profile = profile;
      _voucherList = vouchers;
      _loading = false;
    });

    context.read<FavouritesService>().load();
  }

  Future<void> _addPhone() async {
    final ok = await ensureCustomerPhone(context);
    if (ok && mounted) await _load();
  }

  Future<void> _signOut() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${l10n.signOut}?'),
        content: Text(l10n.t(
          'You will need to sign in again to order.',
          'هتحتاج تسجل دخول تاني عشان تطلب.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.signOut)),
        ],
      ),
    );
    if (ok == true && mounted) {
      // Drop cached likes so the next customer to sign in starts clean.
      context.read<FavouritesService>().clear();
      await context.read<AuthService>().signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final localeService = context.watch<LocaleService>();
    final l10n = AppLocalizations.of(context);
    final name = _profile?['display_name'] as String? ?? auth.email ?? 'Customer';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return Scaffold(
      backgroundColor: kLightScaffold,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 56, 20, 24),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            kPrimaryColor.withValues(alpha: 0.12),
                            kLightCream,
                          ],
                        ),
                      ),
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 40,
                            backgroundColor: kPrimaryColor,
                            child: Text(
                              initial,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: kTextPrimary,
                            ),
                          ),
                          Text(
                            auth.email ?? '',
                            style: const TextStyle(color: kTextSecondary),
                          ),
                          if (isValidPhone(_profile?['phone'] as String?)) ...[
                            const SizedBox(height: 4),
                            Text(
                              _profile!['phone'] as String,
                              style: const TextStyle(color: kTextSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.all(16),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        if (!isValidPhone(_profile?['phone'] as String?)) ...[
                          _phonePrompt(l10n),
                          const SizedBox(height: 16),
                        ],
                        if (_voucherList.isNotEmpty) ...[
                          _vouchersCard(l10n),
                          const SizedBox(height: 16),
                        ],
                        _sectionTitle(l10n.account),
                        _SettingsTile(
                          icon: Icons.favorite_border_rounded,
                          title: l10n.t('Liked', 'المفضلة'),
                          subtitle: context.watch<FavouritesService>().isEmpty
                              ? l10n.t(
                                  'Restaurants and dishes you saved',
                                  'المطاعم والأطباق التي حفظتها',
                                )
                              : l10n.t(
                                  '${context.watch<FavouritesService>().count} saved',
                                  '${context.watch<FavouritesService>().count} محفوظ',
                                ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const FavouritesScreen(),
                              ),
                            );
                          },
                        ),
                        _SettingsTile(
                          icon: Icons.local_activity_outlined,
                          title: l10n.t('My vouchers', 'كوبوناتي'),
                          subtitle: l10n.t(
                            '${_voucherList.where((v) => v.isUsable).length} ready to use',
                            '${_voucherList.where((v) => v.isUsable).length} جاهزة للاستخدام',
                          ),
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const VouchersScreen(),
                              ),
                            );
                            _load();
                          },
                        ),
                        _SettingsTile(
                          icon: Icons.person_outline_rounded,
                          title: l10n.personalInfo,
                          subtitle: l10n.personalInfoSub,
                          onTap: () async {
                            if (_profile == null) return;
                            final saved = await Navigator.of(context).push<bool>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    EditProfileScreen(initialProfile: _profile!),
                              ),
                            );
                            if (saved == true) _load();
                          },
                        ),
                        _SettingsTile(
                          icon: Icons.location_on_outlined,
                          title: l10n.savedAddresses,
                          subtitle: l10n.savedAddressesSub,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const AddressesScreen(),
                              ),
                            );
                          },
                        ),
                        _SettingsTile(
                          icon: Icons.credit_card_outlined,
                          title: l10n.savedCards,
                          subtitle: l10n.savedCardsSub,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const SavedCardsScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 20),
                        _sectionTitle(l10n.preferences),
                        _SettingsTile(
                          icon: Icons.notifications_outlined,
                          title: l10n.notifications,
                          subtitle: l10n.notificationsSub,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const NotificationSettingsScreen(),
                              ),
                            );
                          },
                        ),
                        _SettingsTile(
                          icon: Icons.language_rounded,
                          title: l10n.language,
                          subtitle: localeService.isArabic
                              ? l10n.languageArabic
                              : l10n.languageEnglish,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const LanguageSettingsScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 20),
                        _sectionTitle(l10n.support),
                        _SettingsTile(
                          icon: Icons.help_outline_rounded,
                          title: l10n.helpSupport,
                          subtitle: l10n.t(
                            'Chat with our support team',
                            'تواصل مع فريق الدعم',
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const SupportScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 24),
                        OutlinedButton.icon(
                          onPressed: _signOut,
                          icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                          label: Text(
                            l10n.signOut,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            side: const BorderSide(color: Colors.redAccent),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 32),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          color: kTextSecondary,
          fontSize: 13,
        ),
      ),
    );
  }

  /// Nudge shown until a phone number exists, because ordering is blocked
  /// without one.
  Widget _phonePrompt(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.phone_outlined, color: Colors.deepOrange, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('Add your phone number', 'أضف رقم هاتفك'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.t(
                    'Required before you can place an order.',
                    'مطلوب قبل أن تتمكن من إتمام أي طلب.',
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: kTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // The app-wide FilledButton theme asks for infinite width, which
          // would starve the text column beside it, so bound it here.
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: _addPhone,
            child: Text(l10n.t('Add', 'إضافة')),
          ),
        ],
      ),
    );
  }

  /// Preview of the vouchers waiting to be used, so the offer is visible
  /// without a detour into another screen.
  Widget _vouchersCard(AppLocalizations l10n) {
    final usable = _voucherList.where((v) => v.isUsable).toList();
    final preview = (usable.isEmpty ? _voucherList : usable).take(2).toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_activity_rounded,
                  size: 18, color: kPrimaryColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  usable.isEmpty
                      ? l10n.t('Your vouchers', 'كوبوناتك')
                      : l10n.t(
                          '${usable.length} voucher(s) ready',
                          '${usable.length} كوبون جاهز',
                        ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: kTextPrimary,
                  ),
                ),
              ),
              if (_voucherList.length > preview.length)
                TextButton(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const VouchersScreen(),
                      ),
                    );
                    _load();
                  },
                  child: Text(l10n.t('See all', 'عرض الكل')),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (final v in preview) ...[
            VoucherCard(voucher: v, compact: true),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap,
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: kPrimaryColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: kPrimaryColor, size: 22),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: kTextSecondary),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: kTextSecondary),
      ),
    );
  }
}
