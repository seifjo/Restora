import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:restora_rider/config.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/utils/app_images.dart';
import 'package:restora_rider/widgets/auth_background.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _createdId;

  Future<void> _register() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter your name');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = const Uuid().v4();
      final phone = _phoneCtrl.text.trim();
      final row = await withTimeout(
        Supabase.instance.client
            .from('riders')
            .insert({
              'id': id,
              'name': name,
              'phone': phone.isEmpty ? null : phone,
              'status': 'UNASSIGNED',
              'restaurant_id': null,
              'is_online': false,
            })
            .select()
            .single(),
        seconds: 15,
      );
      await RiderSession.instance.saveLocal(Map<String, dynamic>.from(row));
      if (!mounted) return;
      setState(() {
        _busy = false;
        _createdId = id;
      });
    } on TimeoutException {
      setState(() {
        _busy = false;
        _error = friendlyAppError(TimeoutException('timeout'));
      });
    } on PostgrestException catch (e) {
      setState(() {
        _busy = false;
        _error = friendlyAppError(e);
      });
    } catch (e) {
      setState(() {
        _busy = false;
        _error = friendlyAppError(e);
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_createdId != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Account created')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.verified_rounded,
                  size: 64,
                  color: Color(0xFF2DD4BF),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Save this Rider ID',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'If you uninstall the app, you will need this ID to sign back in.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF151C24),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF2DD4BF)),
                  ),
                  child: SelectableText(
                    _createdId!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2DD4BF),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _createdId!));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Rider ID copied')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy Rider ID'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Continue to app'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      resizeToAvoidBottomInset: true,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Create Rider ID'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: AuthBackground(
        image: AppImages.photoApp,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 16,
              bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Create a permanent account. Give your Rider ID to the restaurant manager after signup.',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Full name *',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Phone (optional)',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ],
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: _busy ? null : _register,
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Create account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
