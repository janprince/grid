import 'package:geolocator/geolocator.dart';

/// Why the phone's location couldn't be read, in words the app can show.
class LocationProblem implements Exception {
  const LocationProblem(this.message, {this.openSettings = false});

  final String message;

  /// True when only the phone's settings can fix it (permission refused for good).
  final bool openSettings;

  @override
  String toString() => message;
}

/// The phone's current position, asked for only when the person taps
/// "Use my current location". Uses the phone's own location services; no
/// map service is involved.
class DeviceLocation {
  const DeviceLocation();

  Future<({double latitude, double longitude})> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationProblem(
        'Location is off on your phone. Turn it on and try again.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationProblem(
        'GRID can’t use your location. Allow it in your phone’s settings, '
        'or choose your area below.',
        openSettings: true,
      );
    }
    if (permission == LocationPermission.denied) {
      throw const LocationProblem(
        'GRID needs your permission to use your location. You can choose '
        'your area below instead.',
      );
    }
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return (latitude: position.latitude, longitude: position.longitude);
    } on Object {
      throw const LocationProblem(
        'Couldn’t find your location. Move near a window or outside and try '
        'again, or choose your area below.',
      );
    }
  }

  Future<void> openSettings() => Geolocator.openAppSettings();
}
