import 'package:background_geolocation/background_geolocation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<MethodCall> calls = <MethodCall>[];

  setUp(() {
    calls.clear();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BgGeoChannels.methodChannel, null);
  });

  void mockChannel(Future<dynamic> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      BgGeoChannels.methodChannel,
      (MethodCall call) async {
        calls.add(call);
        return handler(call);
      },
    );
  }

  Map<String, dynamic> sampleStateMap({
    bool enabled = true,
    bool isMoving = false,
  }) =>
      <String, dynamic>{
        'enabled': enabled,
        'isMoving': isMoving,
        'trackingMode': 1,
        'schedulerEnabled': false,
        'odometer': 123.5,
        'isFirstBoot': false,
        'geolocation': <String, dynamic>{
          'desiredAccuracy': -1,
          'distanceFilter': 15.0,
          'stationaryRadius': 150.0,
          'geofenceProximityRadius': 1000.0,
          'geofenceInitialTriggerEntry': true,
        },
        'app': <String, dynamic>{
          'stopOnTerminate': false,
          'startOnBoot': true,
          'heartbeatInterval': 60,
        },
        'http': <String, dynamic>{
          'url': 'https://example.com/locations',
          'method': 'POST',
          'autoSync': true,
          'batchSync': true,
          'rootProperty': '.',
        },
        'authorization': <String, dynamic>{'strategy': 'JWT'},
        'activity': <String, dynamic>{
          'minimumActivityRecognitionConfidence': 75,
        },
        'persistence': <String, dynamic>{
          'persistMode': 2,
          'maxDaysToPersist': 3,
        },
        'logger': <String, dynamic>{
          'debug': true,
          'logLevel': 5,
        },
      };

  Map<String, dynamic> sampleLocationMap({Map<String, dynamic>? geofence}) =>
      <String, dynamic>{
        'uuid': 'loc-001',
        'timestamp': '2026-12-15T10:00:00.000Z',
        'age': 25,
        'event': geofence != null ? 'geofence' : '',
        'is_moving': true,
        'odometer': 42.5,
        'odometer_error': 3.2,
        'mock': false,
        'coords': <String, dynamic>{
          'latitude': 29.5588,
          'longitude': 106.2312,
          'accuracy': 6.4,
          'altitude': 280.0,
          'speed': 1.5,
          'heading': 90.0,
        },
        'activity': <String, dynamic>{
          'type': 'walking',
          'confidence': 95,
        },
        'battery': <String, dynamic>{
          'level': 0.88,
          'is_charging': false,
        },
        if (geofence != null) 'geofence': geofence,
      };

  group('Config & State', () {
    test('serializes compound Config cleanly and parses State', () async {
      mockChannel((MethodCall call) async {
        expect(call.method, 'ready');
        final Map<dynamic, dynamic> args =
            call.arguments as Map<dynamic, dynamic>;
        expect(args['reset'], isTrue);
        expect((args['geolocation'] as Map)['desiredAccuracy'], -1);
        expect((args['geolocation'] as Map)['distanceFilter'], 15.0);
        expect((args['http'] as Map)['rootProperty'], '.');
        expect((args['logger'] as Map)['logLevel'], 5);
        return sampleStateMap();
      });

      final State state = await BackgroundGeolocation.ready(
        const Config(
          reset: true,
          geolocation: GeoConfig(
            desiredAccuracy: DesiredAccuracy.high,
            distanceFilter: 15.0,
            stationaryRadius: 150.0,
          ),
          http: HttpConfig(
            url: 'https://example.com/locations',
            batchSync: true,
            rootProperty: '.',
          ),
          logger: LoggerConfig(debug: true, logLevel: LogLevel.verbose),
        ),
      );

      expect(state.enabled, isTrue);
      expect(state.odometer, 123.5);
      expect(state.trackingMode, TrackingMode.location);
      expect(state.geolocation.desiredAccuracy, DesiredAccuracy.high);
      expect(state.geolocation.distanceFilter, 15.0);
      expect(state.http.rootProperty, '.');
      expect(state.logger.logLevel, LogLevel.verbose);
    });

    test('changePace returns updated State', () async {
      mockChannel((MethodCall call) async {
        expect(call.method, 'changePace');
        expect(call.arguments, isTrue);
        return sampleStateMap(isMoving: true);
      });

      final State state = await BackgroundGeolocation.changePace(true);
      expect(state.isMoving, isTrue);
    });
  });

  group('Locations & Errors', () {
    test('getCurrentPosition parses Location and GeofenceTrigger', () async {
      mockChannel((MethodCall call) async {
        expect(call.method, 'getCurrentPosition');
        return sampleLocationMap(
          geofence: <String, dynamic>{
            'identifier': 'hq',
            'action': 'ENTER',
            'timestamp': '2026-12-15T10:00:00.000Z',
          },
        );
      });

      final Location loc = await BackgroundGeolocation.getCurrentPosition(
        const CurrentPositionOptions(timeout: 15, samples: 2),
      );
      expect(loc.uuid, 'loc-001');
      expect(loc.coords.latitude, closeTo(29.5588, 1e-6));
      expect(loc.activity.type, 'walking');
      expect(loc.battery.level, closeTo(0.88, 1e-6));
      expect(loc.geofence?.identifier, 'hq');
      expect(loc.geofence?.action, 'ENTER');
    });

    test('getCurrentPosition maps numeric PlatformException to LocationError',
        () async {
      mockChannel((MethodCall call) async {
        throw PlatformException(code: '408', message: 'Location timeout');
      });

      await expectLater(
        BackgroundGeolocation.getCurrentPosition(),
        throwsA(
          isA<LocationError>()
              .having((LocationError e) => e.code, 'code', 408)
              .having(
                (LocationError e) => e.message,
                'message',
                'Location timeout',
              ),
        ),
      );
    });
  });

  group('Geofences', () {
    test('polygon and circular geofences round-trip cleanly', () async {
      final List<Map<String, dynamic>> stored = <Map<String, dynamic>>[];
      mockChannel((MethodCall call) async {
        switch (call.method) {
          case 'addGeofence':
            stored.add(
              Map<String, dynamic>.from(call.arguments as Map),
            );
            return true;
          case 'getGeofences':
            return stored;
          case 'getGeofence':
            throw PlatformException(code: '404', message: 'Not found');
          case 'removeGeofences':
            return true;
          default:
            return null;
        }
      });

      await BackgroundGeolocation.addGeofence(
        const Geofence(
          identifier: 'circle-1',
          latitude: 29.5588,
          longitude: 106.2312,
          radius: 200,
          notifyOnEntry: true,
          notifyOnExit: true,
        ),
      );
      await BackgroundGeolocation.addGeofence(
        const Geofence(
          identifier: 'poly-1',
          vertices: <List<double>>[
            <double>[29.560, 106.229],
            <double>[29.560, 106.233],
            <double>[29.557, 106.233],
            <double>[29.557, 106.229],
          ],
          notifyOnEntry: true,
          notifyOnExit: true,
        ),
      );

      final List<Geofence> list = await BackgroundGeolocation.geofences;
      expect(list, hasLength(2));
      expect(list[0].isPolygon, isFalse);
      expect(list[1].isPolygon, isTrue);
      expect(list[1].vertices, hasLength(4));

      // 404 maps to null
      expect(await BackgroundGeolocation.getGeofence('missing'), isNull);

      // Empty list is a local no-op
      final int before = calls.length;
      expect(await BackgroundGeolocation.removeGeofences(<String>[]), isTrue);
      expect(calls.length, before);

      // Null removes all
      expect(await BackgroundGeolocation.removeGeofences(), isTrue);
      expect(calls.last.method, 'removeGeofences');
      expect(calls.last.arguments, isNull);
    });
  });

  group('Events, Permissions, Logger & DeviceSettings', () {
    test('ActivityChangeEvent accepts both activity and type keys', () {
      final ActivityChangeEvent a = ActivityChangeEvent.fromMap(
        <String, dynamic>{'activity': 'still', 'confidence': 95},
      );
      final ActivityChangeEvent b = ActivityChangeEvent.fromMap(
        <String, dynamic>{'type': 'running', 'confidence': 80},
      );
      expect(a.activity, 'still');
      expect(a.confidence, 95);
      expect(b.activity, 'running');
      expect(b.confidence, 80);
    });

    test('requestPermission, Logger, and DeviceSettings invoke expected channels',
        () async {
      mockChannel((MethodCall call) async {
        switch (call.method) {
          case 'requestPermission':
            return 3;
          case 'log':
            return true;
          case 'getLog':
            return '2026-12-15 INFO [Test] ok';
          case 'isIgnoringBatteryOptimizations':
            return true;
          case 'requestSettings':
            return <String, dynamic>{
              'action': call.arguments,
              'manufacturer': 'TestVendor',
              'seen': false,
            };
          default:
            return true;
        }
      });

      final AuthorizationStatus status =
          await BackgroundGeolocation.requestPermission();
      expect(status, AuthorizationStatus.always);

      await Logger.info('hello');
      expect(await Logger.getLog(const SqlQuery(limit: 10)), contains('ok'));
      expect(await DeviceSettings.isIgnoringBatteryOptimizations(), isTrue);
      final DeviceSettingsRequest req =
          await DeviceSettings.showIgnoreBatteryOptimizations();
      expect(req.action, DeviceSettings.actionIgnoreBatteryOptimizations);
      expect(req.manufacturer, 'TestVendor');
    });
  });
}
