import 'package:flutter/material.dart';
import 'package:restora_rider/screens/register_screen.dart';
import 'package:restora_rider/screens/sign_in_screen.dart';

/// First screen: create account or recover with Rider ID.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.onAuthed});
  final VoidCallback onAuthed;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Image.asset(
                    'assets/app_icon.png',
                    width: 112,
                    height: 112,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Delivra',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 10),
              const Text(
                'Deliver orders for your restaurant.\nSave your Rider ID — you can sign back in anytime.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () async {
                  final ok = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => const RegisterScreen(),
                    ),
                  );
                  if (ok == true) onAuthed();
                },
                child: const Text('Create new Rider ID'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () async {
                  final ok = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => const SignInScreen(),
                    ),
                  );
                  if (ok == true) onAuthed();
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  side: const BorderSide(color: Color(0xFF2DD4BF)),
                  foregroundColor: const Color(0xFF2DD4BF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('I already have a Rider ID'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Uninstalled the app? Use Sign in with your Rider ID to restore your account.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.white38),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
