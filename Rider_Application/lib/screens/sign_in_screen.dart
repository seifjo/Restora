import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/utils/app_images.dart';
import 'package:restora_rider/widgets/auth_background.dart';

/// Recover account after reinstall using permanent Rider ID.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _idCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _signIn() async {
    final id = _idCtrl.text.trim();
    if (id.isEmpty) {
      setState(() => _error = 'Paste your Rider ID');
      return;
    }
    // Basic UUID shape check (soft).
    if (id.length < 30) {
      setState(() => _error = 'That does not look like a full Rider ID');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final row = await RiderSession.instance.fetchById(id);
      if (row == null) {
        setState(() {
          _busy = false;
          _error = 'No rider found for this ID. Check and try again.';
        });
        return;
      }
      await RiderSession.instance.saveLocal(row);
      if (!mounted) return;
      Navigator.pop(context, true);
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

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty) {
      _idCtrl.text = text;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Sign in'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: AuthBackground(
        image: AppImages.photoAuth,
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
                const Icon(
                  Icons.lock_open_rounded,
                  size: 48,
                  color: Color(0xFF2DD4BF),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Restore your account',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Enter the Rider ID you saved when you created your account. Ask your manager if you lost it — they can look it up under Riders.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, height: 1.35),
                ),
                const SizedBox(height: 28),
                TextField(
                  controller: _idCtrl,
                  enabled: !_busy,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _busy ? null : _signIn(),
                  decoration: InputDecoration(
                    labelText: 'Rider ID',
                    hintText: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
                    prefixIcon: const Icon(Icons.badge_outlined),
                    suffixIcon: IconButton(
                      tooltip: 'Paste',
                      onPressed: _busy ? null : _paste,
                      icon: const Icon(Icons.content_paste),
                    ),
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
                  onPressed: _busy ? null : _signIn,
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
