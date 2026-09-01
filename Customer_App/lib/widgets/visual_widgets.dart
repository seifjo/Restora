import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';

/// Gradient letter avatar — replaces generic Material icons.
class LetterAvatar extends StatelessWidget {
  const LetterAvatar({
    super.key,
    required this.label,
    this.size = 56,
    this.radius = 12,
    this.imageUrl,
  });

  final String label;
  final double size;
  final double radius;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    // Callers pass a URL they have already resolved and cache-busted. Running
    // the restaurant-branding rewrite over it again would move a product photo
    // into the wrong bucket and silently degrade it to the gradient letter.
    final bustUrl = imageUrl?.trim();
    if (bustUrl != null && bustUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          bustUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _gradientBox(),
        ),
      );
    }
    return _gradientBox();
  }

  Widget _gradientBox() {
    final hash = label.hashCode.abs();
    final hue = (hash % 360).toDouble();
    final letter = label.trim().isEmpty ? '?' : label.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSLColor.fromAHSL(1, hue, 0.55, 0.55).toColor(),
            HSLColor.fromAHSL(1, (hue + 40) % 360, 0.6, 0.45).toColor(),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

/// Text rating badge instead of star icon.
class RatingBadge extends StatelessWidget {
  const RatingBadge({
    super.key,
    required this.rating,
    this.count = 0,
  });

  final double rating;
  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count > 0 ? rating.toStringAsFixed(1) : 'New';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3D6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        count > 0 ? '$label ★' : label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFFB8860B),
        ),
      ),
    );
  }
}

/// Emoji category chip instead of Material icon circles.
class EmojiCategoryChip extends StatelessWidget {
  const EmojiCategoryChip({
    super.key,
    required this.emoji,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String emoji;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: selected
                    ? kPrimaryColor.withValues(alpha: 0.14)
                    : kLightSurface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? kPrimaryColor : kBorderLight,
                  width: selected ? 2 : 1,
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: kPrimaryColor.withValues(alpha: 0.2),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(emoji, style: const TextStyle(fontSize: 26)),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? kPrimaryColor : kTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pulsing dot for live / waiting states.
class PulsingDot extends StatefulWidget {
  const PulsingDot({super.key, required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        final scale = 1 + 0.35 * math.sin(t * math.pi * 2);
        final opacity = 0.35 + 0.45 * (0.5 + 0.5 * math.sin(t * math.pi * 2));
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: widget.size * scale * 2.2,
              height: widget.size * scale * 2.2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color.withValues(alpha: opacity * 0.35),
              ),
            ),
            Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Text-only bottom nav label (no icons).
class NavTextDestination extends StatelessWidget {
  const NavTextDestination({
    super.key,
    required this.label,
    required this.selected,
  });

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? kPrimaryColor.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          color: selected ? kPrimaryColor : kTextSecondary,
        ),
      ),
    );
  }
}

/// Shimmer loading bar for skeleton states.
class ShimmerBar extends StatefulWidget {
  const ShimmerBar({super.key, this.height = 14, this.width = double.infinity});

  final double height;
  final double width;

  @override
  State<ShimmerBar> createState() => _ShimmerBarState();
}

class _ShimmerBarState extends State<ShimmerBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(
              begin: Alignment(-1 + _ctrl.value * 2, 0),
              end: Alignment(-0.5 + _ctrl.value * 2, 0),
              colors: const [
                Color(0xFFE8ECF4),
                Color(0xFFF5F7FB),
                Color(0xFFE8ECF4),
              ],
            ),
          ),
        );
      },
    );
  }
}
