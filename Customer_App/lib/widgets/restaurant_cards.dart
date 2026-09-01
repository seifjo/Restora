import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/utils/storage_urls.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

String deliveryEtaLabel(RestaurantSummary r) {
  final base = 20 + (r.id.hashCode.abs() % 16);
  return '$base-${base + 15} mins';
}

class OffersBadge extends StatelessWidget {
  const OffersBadge({super.key, this.label = 'Offers'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: kAccentGreen,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: kTextPrimary,
        ),
      ),
    );
  }
}

class RestaurantLogo extends StatelessWidget {
  const RestaurantLogo({
    super.key,
    required this.restaurant,
    this.size = 56,
    this.radius = 12,
  });

  final RestaurantSummary restaurant;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = cacheBustedUrl(
      restaurant.logo ?? restaurant.coverImage,
      updatedAt: restaurant.updatedAt,
    );
    return LetterAvatar(
      label: restaurant.name,
      size: size,
      radius: radius,
      imageUrl: url.isEmpty ? null : url,
    );
  }
}

/// Compact card for "Top rated" horizontal list.
class TopRatedRestaurantCard extends StatelessWidget {
  const TopRatedRestaurantCard({
    super.key,
    required this.restaurant,
    required this.onTap,
  });

  final RestaurantSummary restaurant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 280,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kLightSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kBorderLight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Stack(
              children: [
                RestaurantLogo(restaurant: restaurant, size: 72),
                if (restaurant.isFeatured)
                  const Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Center(child: OffersBadge()),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    restaurant.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: kTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      RatingBadge(
                        rating: restaurant.averageRating,
                        count: restaurant.ratingCount,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${deliveryEtaLabel(restaurant)} • ${formatMoney(restaurant.deliveryFee)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: kTextSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Large horizontal card for main restaurant feed.
class FeedRestaurantCard extends StatelessWidget {
  const FeedRestaurantCard({
    super.key,
    required this.restaurant,
    required this.onTap,
  });

  final RestaurantSummary restaurant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: kLightSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kBorderLight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(18),
                  ),
                  child: SizedBox(
                    width: 130,
                    height: 130,
                    child: restaurant.coverImage != null
                        ? Image.network(
                            cacheBustedUrl(
                              restaurant.coverImage,
                              updatedAt: restaurant.updatedAt,
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _coverFallback(),
                          )
                        : _coverFallback(),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: RestaurantLogo(restaurant: restaurant, size: 36, radius: 8),
                ),
                if (restaurant.isFeatured)
                  const Positioned(
                    bottom: 8,
                    left: 8,
                    child: OffersBadge(label: '25% off'),
                  ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      restaurant.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: kTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        RatingBadge(
                          rating: restaurant.averageRating,
                          count: restaurant.ratingCount,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${deliveryEtaLabel(restaurant)} • ${formatMoney(restaurant.deliveryFee)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: kTextSecondary,
                      ),
                    ),
                    if (restaurant.minimumOrder > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Min order ${formatMoney(restaurant.minimumOrder)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: kTextSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coverFallback() {
    return LetterAvatar(
      label: restaurant.name,
      size: 130,
      radius: 0,
    );
  }
}

class HomeFilterChip extends StatelessWidget {
  const HomeFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: selected ? kPrimaryColor : kTextSecondary),
              const SizedBox(width: 4),
            ],
            Text(label),
          ],
        ),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: kPrimaryColor.withValues(alpha: 0.12),
        backgroundColor: kLightSurface,
        side: BorderSide(
          color: selected ? kPrimaryColor : kBorderLight,
        ),
        labelStyle: TextStyle(
          color: selected ? kPrimaryColor : kTextPrimary,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
    );
  }
}

class CategoryCircle extends StatelessWidget {
  const CategoryCircle({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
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
              duration: const Duration(milliseconds: 200),
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: selected ? kPrimaryColor.withValues(alpha: 0.15) : kLightSurface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? kPrimaryColor : kBorderLight,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Icon(
                icon,
                color: selected ? kPrimaryColor : kTextSecondary,
              ),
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
