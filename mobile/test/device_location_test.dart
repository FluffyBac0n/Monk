import 'dart:async';

import 'package:eurotrex/core/location/device_location.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;

class _LocationPlatform extends geo.GeolocatorPlatform {
  bool enabled = true;
  geo.LocationPermission permission = geo.LocationPermission.whileInUse;
  geo.LocationPermission requestedPermission =
      geo.LocationPermission.whileInUse;
  int requests = 0;
  int fixes = 0;
  Object? failure;
  geo.LocationSettings? settings;

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<geo.LocationPermission> checkPermission() async => permission;
  @override
  Future<geo.LocationPermission> requestPermission() async {
    requests++;
    return requestedPermission;
  }

  @override
  Future<geo.Position> getCurrentPosition({
    geo.LocationSettings? locationSettings,
  }) async {
    fixes++;
    settings = locationSettings;
    if (failure case final error?) throw error;
    return geo.Position(
      latitude: 34.89,
      longitude: 32.87,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 100,
      altitudeAccuracy: 2,
      heading: 0,
      headingAccuracy: 1,
      speed: 0,
      speedAccuracy: 1,
    );
  }
}

void main() {
  late _LocationPlatform platform;
  late geo.GeolocatorPlatform previous;
  late ProviderContainer container;
  setUp(() {
    previous = geo.GeolocatorPlatform.instance;
    platform = _LocationPlatform();
    geo.GeolocatorPlatform.instance = platform;
    container = ProviderContainer();
  });
  tearDown(() {
    container.dispose();
    geo.GeolocatorPlatform.instance = previous;
  });

  test(
    'fresh report GPS retains coordinates, accuracy and bounded high-accuracy request',
    () async {
      final read = container.read(deviceLocationReaderProvider);
      final fix = await read();
      await read();
      expect(fix.latitude, 34.89);
      expect(fix.longitude, 32.87);
      expect(fix.accuracyM, 5);
      expect(platform.fixes, 2);
      expect(platform.settings!.accuracy, geo.LocationAccuracy.high);
      expect(platform.settings!.timeLimit, const Duration(seconds: 15));
    },
  );
  test('disabled services fail without starting GPS', () async {
    platform.enabled = false;
    await expectLater(
      container.read(deviceLocationReaderProvider)(),
      throwsA(isA<LocationServicesDisabledException>()),
    );
    expect(platform.fixes, 0);
  });
  test('new foreground permission can grant a GPS request', () async {
    platform.permission = geo.LocationPermission.denied;
    await container.read(deviceLocationReaderProvider)();
    expect(platform.requests, 1);
    expect(platform.fixes, 1);
  });
  test('denied permission fails without requesting a fix', () async {
    platform.permission = geo.LocationPermission.denied;
    platform.requestedPermission = geo.LocationPermission.denied;
    await expectLater(
      container.read(deviceLocationReaderProvider)(),
      throwsA(isA<LocationPermissionDeniedException>()),
    );
    expect(platform.fixes, 0);
  });
  test('permanent denial does not repeatedly prompt', () async {
    platform.permission = geo.LocationPermission.deniedForever;
    await expectLater(
      container.read(deviceLocationReaderProvider)(),
      throwsA(isA<LocationPermissionDeniedException>()),
    );
    expect(platform.requests, 0);
    expect(platform.fixes, 0);
  });
  test('a timed-out GPS request does not prevent a successful retry', () async {
    platform.failure = TimeoutException('No fix');
    final read = container.read(deviceLocationReaderProvider);
    await expectLater(read(), throwsA(isA<TimeoutException>()));
    platform.failure = null;
    expect((await read()).latitude, 34.89);
    expect(platform.fixes, 2);
  });
}
