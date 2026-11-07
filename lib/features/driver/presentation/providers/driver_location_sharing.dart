import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../location/data/services/location_service.dart';
import 'driver_providers.dart';

/// A GPS fix, as driver mode needs it.
typedef DriverFix = ({double latitude, double longitude});

/// The phone's position while driver mode is open. A provider so tests can
/// feed fixed points instead of the real GPS.
final driverPositionsProvider = Provider<Stream<DriverFix> Function()>((ref) {
  return () => Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 15),
      ).map((p) => (latitude: p.latitude, longitude: p.longitude));
});

/// Asks for location permission (once; the OS remembers the answer).
final driverLocationPermissionProvider = Provider<Future<LocationPermissionResult> Function()>((ref) {
  return () => LocationService().ensurePermission();
});

enum LocationSharing {
  /// No order is out for delivery: nothing to share.
  off,
  starting,

  /// The customer sees the driver move on their map.
  sharing,
  denied,
  serviceOff,
}

/// While the driver has an order out for delivery, sends the phone's position
/// to it (at most every [minInterval]); the customer's map follows through the
/// existing 'driver' broadcast. Stops by itself when nothing is on the road or
/// driver mode closes. Foreground only: it runs while driver mode is open.
class DriverLocationSharingNotifier extends AutoDisposeNotifier<LocationSharing> {
  static const minInterval = Duration(seconds: 10);

  StreamSubscription<DriverFix>? _sub;
  DateTime? _lastSent;
  bool _starting = false;

  @override
  LocationSharing build() {
    ref.onDispose(() => _sub?.cancel());
    ref.listen(driverOrdersProvider, (_, next) => _sync());
    Future.microtask(_sync);
    return LocationSharing.off;
  }

  /// Try again after the driver granted the permission in Settings.
  Future<void> retry() async {
    await _sub?.cancel();
    _sub = null;
    await _sync();
  }

  bool get _hasOrderOnTheRoad =>
      (ref.read(driverOrdersProvider).valueOrNull ?? const []).any((o) => o.isPickedUp);

  Future<void> _sync() async {
    if (!_hasOrderOnTheRoad) {
      await _sub?.cancel();
      _sub = null;
      _lastSent = null;
      state = LocationSharing.off;
      return;
    }
    if (_sub != null || _starting) return;
    _starting = true;
    state = LocationSharing.starting;
    try {
      final permission = await ref.read(driverLocationPermissionProvider)();
      if (permission != LocationPermissionResult.granted) {
        state = permission == LocationPermissionResult.serviceDisabled ? LocationSharing.serviceOff : LocationSharing.denied;
        return;
      }
      _sub = ref.read(driverPositionsProvider)().listen(_send, onError: (_) {});
      state = LocationSharing.sharing;
    } catch (_) {
      state = LocationSharing.denied;
    } finally {
      _starting = false;
    }
  }

  Future<void> _send(DriverFix fix) async {
    final now = DateTime.now();
    if (_lastSent != null && now.difference(_lastSent!) < minInterval) return;
    _lastSent = now;
    final onTheRoad = (ref.read(driverOrdersProvider).valueOrNull ?? const []).where((o) => o.isPickedUp);
    for (final order in onTheRoad) {
      try {
        await ref.read(driverRepositoryProvider).updateLocation(order.id, fix.latitude, fix.longitude);
      } catch (_) {
        // A missed fix is fine: the next one follows in seconds.
      }
    }
  }
}

final driverLocationSharingProvider = AutoDisposeNotifierProvider<DriverLocationSharingNotifier, LocationSharing>(
  DriverLocationSharingNotifier.new,
);
