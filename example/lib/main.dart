import 'package:background_geolocation/background_geolocation.dart';
import 'package:flutter/material.dart';

import 'home_page.dart';

/// 后台无界面（Headless）事件回调入口：应用退至后台或被系统回收后由原生引擎唤醒。
@pragma('vm:entry-point')
Future<void> backgroundGeolocationHeadlessTask(HeadlessEvent event) async {
  debugPrint('[Headless] ${event.name}: ${event.event}');
  if (event.name == BgGeoEventName.heartbeat) {
    final int taskId = await BackgroundGeolocation.startBackgroundTask();
    try {
      await BackgroundGeolocation.getCurrentPosition(
        const CurrentPositionOptions(samples: 1, persist: true),
      );
    } catch (_) {
      // 忽略单次定位超时
    } finally {
      await BackgroundGeolocation.stopBackgroundTask(taskId);
    }
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BackgroundGeolocationDemoApp());
  BackgroundGeolocation.registerHeadlessTask(backgroundGeolocationHeadlessTask);
}

class BackgroundGeolocationDemoApp extends StatelessWidget {
  const BackgroundGeolocationDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '后台定位示例',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1565C0)),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}
