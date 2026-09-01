/// Fix restaurant logo/cover URLs and cache-bust image loads.
library;

/// Rewrites legacy `product-images` branding URLs to `restaurant-assets`.
String? resolveRestaurantAssetUrl(String? url, {String? restaurantId}) {
  if (url != null && url.trim().isNotEmpty) {
    return _rewriteBucket(url.trim());
  }
  if (restaurantId == null || restaurantId.isEmpty) return null;
  return null;
}

String? resolveRestaurantLogo(String? url, String restaurantId, {String? supabaseUrl}) {
  final resolved = resolveRestaurantAssetUrl(url, restaurantId: restaurantId);
  if (resolved != null) return resolved;
  final base = supabaseUrl ?? 'https://fbuksylxoilwrnmupngw.supabase.co';
  return '$base/storage/v1/object/public/restaurant-assets/$restaurantId/logo.png';
}

String? resolveRestaurantCover(String? url, String restaurantId, {String? supabaseUrl}) {
  final resolved = resolveRestaurantAssetUrl(url, restaurantId: restaurantId);
  if (resolved != null) return resolved;
  final base = supabaseUrl ?? 'https://fbuksylxoilwrnmupngw.supabase.co';
  return '$base/storage/v1/object/public/restaurant-assets/$restaurantId/cover.jpg';
}

String _rewriteBucket(String fixed) {

  const productBucket = '/storage/v1/object/public/product-images/';
  const assetsBucket = '/storage/v1/object/public/restaurant-assets/';

  if (fixed.contains(productBucket)) {
    final idx = fixed.indexOf(productBucket);
    final base = fixed.substring(0, idx);
    var path = fixed.substring(idx + productBucket.length);
    final queryIdx = path.indexOf('?');
    if (queryIdx != -1) {
      path = path.substring(0, queryIdx);
    }
    if (path.startsWith('branding/')) {
      path = path.substring('branding/'.length);
    }
    fixed = '$base$assetsBucket$path';
  }

  return fixed;
}

/// Cache-busts a product photo URL.
///
/// Deliberately skips [resolveRestaurantAssetUrl]: that helper rewrites the
/// `product-images` bucket to `restaurant-assets` to repair legacy *branding*
/// uploads, which would send a genuine product photo to a path that does not
/// exist and make it fall back to a placeholder letter.
String cacheBustedProductUrl(String? url, {DateTime? updatedAt}) {
  final trimmed = url?.trim() ?? '';
  if (trimmed.isEmpty) return '';
  final bust = updatedAt?.millisecondsSinceEpoch ??
      DateTime.now().millisecondsSinceEpoch ~/ 60000;
  final sep = trimmed.contains('?') ? '&' : '?';
  return '$trimmed${sep}v=$bust';
}

String cacheBustedUrl(String? url, {DateTime? updatedAt, String? restaurantId}) {
  final resolved = url != null && url.isNotEmpty
      ? resolveRestaurantAssetUrl(url)
      : null;
  if (resolved == null || resolved.isEmpty) return '';
  final bust = updatedAt?.millisecondsSinceEpoch ??
      DateTime.now().millisecondsSinceEpoch ~/ 60000;
  final sep = resolved.contains('?') ? '&' : '?';
  return '$resolved${sep}v=$bust';
}
