/// Location & notification permission requests.
library;

import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

enum LocationAccess {
  granted,
  denied,
  deniedForever,
  serviceDisabled,
}

class PermissionsService {
  Future<bool> isLocationGranted() async {
    return (await checkLocationAccess()) == LocationAccess.granted;
  }

  Future<LocationAccess> checkLocationAccess() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return LocationAccess.serviceDisabled;

    final permission = await Geolocator.checkPermission();
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationAccess.granted;
      case LocationPermission.deniedForever:
        return LocationAccess.deniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationAccess.denied;
    }
  }

  /// Requests permission only when still `denied` (not forever).
  Future<LocationAccess> requestLocationAccess() async {
    final current = await checkLocationAccess();
    if (current == LocationAccess.granted ||
        current == LocationAccess.deniedForever ||
        current == LocationAccess.serviceDisabled) {
      return current;
    }

    final permission = await Geolocator.requestPermission();
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationAccess.granted;
      case LocationPermission.deniedForever:
        return LocationAccess.deniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationAccess.denied;
    }
  }

  Future<bool> requestNotifications() async {
    final status = await Permission.notification.request();
    return status.isGranted || status.isLimited;
  }

  Future<bool> isNotificationGranted() async {
    final status = await Permission.notification.status;
    return status.isGranted || status.isLimited;
  }

  Future<Position?> getCurrentPosition() async {
    final access = await checkLocationAccess();
    if (access != LocationAccess.granted) return null;
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
  }
}
