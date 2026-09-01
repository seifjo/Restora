/// Bundled artwork.
///
/// `photo*` are real photographs and work as full-bleed backgrounds behind a
/// scrim. `hero*` are flat illustrations on white — they must be shown as
/// foreground artwork, never faded into a background, or they disappear.
library;

class AppImages {
  const AppImages._();

  // Photographs — safe as backgrounds.
  static const photoAuth = 'assets/images/photo_auth.jpg';
  static const photoRider = 'assets/images/photo_rider.png';

  // Illustrations — foreground only.
  static const heroDelivery = 'assets/images/hero_delivery.jpg';
  static const heroOrder = 'assets/images/hero_order.jpg';
  static const heroScooter = 'assets/images/hero_scooter.jpg';
}
