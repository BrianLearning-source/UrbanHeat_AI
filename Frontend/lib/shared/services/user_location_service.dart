import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

enum UserLocationStatus {
  available,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  unavailable,
}

/// Hasil pencarian lokasi sekali jalan; tidak pernah melempar error ke UI.
class UserLocationResult {
  const UserLocationResult._(this.status, this.location);

  const UserLocationResult.available(LatLng location)
    : this._(UserLocationStatus.available, location);

  const UserLocationResult.unavailable(UserLocationStatus status)
    : this._(status, null);

  final UserLocationStatus status;
  final LatLng? location;

  bool get isAvailable =>
      status == UserLocationStatus.available && location != null;
}

/// Mengambil lokasi perangkat sekali agar beranda bisa memilih grid terdekat.
class UserLocationService {
  const UserLocationService();

  Future<UserLocationResult> currentLocation({
    bool requestPermission = true,
  }) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (requestPermission && permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return UserLocationResult.unavailable(
          permission == LocationPermission.deniedForever
              ? UserLocationStatus.permissionDeniedForever
              : UserLocationStatus.permissionDenied,
        );
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const UserLocationResult.unavailable(
          UserLocationStatus.serviceDisabled,
        );
      }
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 8),
          ),
        );
      } on TimeoutException {
        position = null;
      }
      position ??= await Geolocator.getLastKnownPosition();
      if (position == null) {
        return const UserLocationResult.unavailable(
          UserLocationStatus.unavailable,
        );
      }
      return UserLocationResult.available(
        LatLng(position.latitude, position.longitude),
      );
    } catch (_) {
      return const UserLocationResult.unavailable(
        UserLocationStatus.unavailable,
      );
    }
  }

  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }
}
