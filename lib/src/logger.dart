import 'channels.dart';
import 'models.dart';

/// Access to the native SQLite diagnostic log store.
abstract final class Logger {
  static Future<void> debug(String message) => _log('debug', message);
  static Future<void> info(String message) => _log('info', message);
  static Future<void> notice(String message) => _log('info', message);
  static Future<void> warn(String message) => _log('warn', message);
  static Future<void> error(String message) => _log('error', message);

  static Future<void> _log(String level, String message) async {
    await BgGeoChannels.methodChannel.invokeMethod<bool>(
      'log',
      <String>[level, message],
    );
  }

  /// Reads formatted native logs filtered by optional [query].
  static Future<String> getLog([SqlQuery? query]) async {
    final String? text = await BgGeoChannels.methodChannel.invokeMethod<String>(
      'getLog',
      query?.toMap(),
    );
    return text ?? '';
  }

  /// Clears all entries in the native log database.
  static Future<bool> destroyLog() async {
    final bool? ok =
        await BgGeoChannels.methodChannel.invokeMethod<bool>('destroyLog');
    return ok ?? false;
  }

  /// Uploads native logs to [url] (optionally filtered by [query]).
  static Future<bool> uploadLog(String url, [SqlQuery? query]) async {
    final bool? ok = await BgGeoChannels.methodChannel.invokeMethod<bool>(
      'uploadLog',
      <Object?>[url, query?.toMap()],
    );
    return ok ?? false;
  }
}
