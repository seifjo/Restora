import 'package:flutter/material.dart';

/// Full-screen photograph behind the rider auth forms.
///
/// The photo is drawn at full opacity and readability comes from a gradient
/// scrim on top — fading the image itself just makes it look washed out and,
/// on a dark theme, nearly invisible.
class AuthBackground extends StatelessWidget {
  const AuthBackground({super.key, required this.image, required this.child});

  final String image;
  final Widget child;

  static const _base = Color(0xFF0B0B0F);

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: _base),
        Image.asset(
          image,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          // Never let a missing asset break the auth screen.
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
        // Scrim: light at the top so the photo reads, opaque at the bottom so
        // the form fields sit on a solid surface.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _base.withValues(alpha: 0.25),
                _base.withValues(alpha: 0.72),
                _base.withValues(alpha: 0.96),
                _base,
              ],
              stops: const [0, 0.42, 0.7, 1],
            ),
          ),
        ),
        child,
      ],
    );
  }
}
