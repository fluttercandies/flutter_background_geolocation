import 'channels.dart';
import 'models.dart';

/// Platform battery-optimization and power-manager settings helpers.
abstract final class DeviceSettings {
  static const String actionPowerManager = 'POWER_MANAGER';
  static const String actionIgnoreBatteryOptimizations =
      'IGNORE_BATTERY_OPTIMIZATIONS';

  /// Returns `true` if the OS already exempts this app from battery throttling.
  static Future<bool> isIgnoringBatteryOptimizations() async {
    final bool? result = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('isIgnoringBatteryOptimizations');
    return result ?? true;
  }

  /// Queries whether battery-optimization settings are available on this device.
  static Future<DeviceSettingsRequest> showIgnoreBatteryOptimizations() =>
      _request(actionIgnoreBatteryOptimizations);

  /// Queries vendor-specific power manager settings availability.
  static Future<DeviceSettingsRequest> showPowerManager() =>
      _request(actionPowerManager);

  /// Opens the system settings screen described by [request].
  static Future<bool> show(DeviceSettingsRequest request) async {
    final bool? ok = await BgGeoChannels.methodChannel.invokeMethod<bool>(
      'showSettings',
      request.action,
    );
    return ok ?? false;
  }

  static Future<DeviceSettingsRequest> _request(String action) async {
    final Map<Object?, Object?>? raw = await BgGeoChannels.methodChannel
        .invokeMapMethod<Object?, Object?>('requestSettings', action);
    if (raw == null) {
      return DeviceSettingsRequest(action: action);
    }
    return DeviceSettingsRequest.fromMap(
      raw.map((Object? k, Object? v) => MapEntry('$k', v)),
    );
  }
}
