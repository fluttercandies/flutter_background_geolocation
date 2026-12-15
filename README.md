# background_geolocation

跨平台 Flutter 后台定位与地理围栏插件，全面支持 **Android**、**iOS** 与 **OpenHarmony**。

## 核心特性

- **三端统一原生引擎**
  - **Android**：Google Play Services `FusedLocationProviderClient` 优先，无 GMS 设备自动降级至 AOSP `LocationManager` + 硬件传感器运动识别，前台服务保活与 `BootReceiver` 开机自启。
  - **iOS**：基于 `CLLocationManager`、`CMMotionActivityManager`、`NWPathMonitor` 与 `UIBackgroundTask` 后台防挂起机制。
  - **OpenHarmony**：基于 `@ohos.geoLocationManager`、`@ohos.resourceschedule.backgroundTaskManager`（`LOCATION` 长时任务）、`@ohos.data.relationalStore`、`@ohos.sensor` 与 `@ohos.net.http`。
- **智能功耗与轨迹质量**
  - 移动 / 静止双态机、静止围栏防漂移守卫、按速度动态伸缩的弹性 `distanceFilter`。
  - 多级定位过滤管线与 1D 自适应 Kalman 平滑、独立里程表累计。
- **无限地理围栏与多边形围栏**
  - 基于 `geofenceProximityRadius` 的空间邻近滑窗调度，突破系统围栏数量上限。
  - 支持圆形围栏与任意多边形围栏（Welzl 最小包围圆粗筛 + 16 点精度圆射线法 PIP 精判），支持 `ENTER` / `EXIT` / `DWELL` 事件。
- **离线优先同步与无界面后台**
  - 本地 SQLite 事务队列持久化、网络恢复自动续传、单条与批量 HTTP 上报、401/403 JWT 自动刷新、服务端 JSON RPC 指令与 Dart Headless 后台回调。

## 快速接入

在 `pubspec.yaml` 中添加依赖：

```yaml
dependencies:
  background_geolocation: ^1.0.0
```

初始化并启动追踪：

```dart
import 'package:background_geolocation/background_geolocation.dart' as bg;

Future<void> initLocation() async {
  bg.BackgroundGeolocation.onLocation((bg.Location location) {
    print('新位置: ${location.coords.latitude}, ${location.coords.longitude}');
  });

  bg.BackgroundGeolocation.onGeofence((bg.GeofenceEvent event) {
    print('围栏事件: ${event.action} ${event.identifier}');
  });

  await bg.BackgroundGeolocation.ready(
    const bg.Config(
      geolocation: bg.GeoConfig(
        desiredAccuracy: bg.DesiredAccuracy.high,
        distanceFilter: 15.0,
        stationaryRadius: 150.0,
      ),
      app: bg.AppConfig(
        stopOnTerminate: false,
        startOnBoot: true,
        notification: bg.NotificationConfig(
          title: '后台定位运行中',
          text: '正在记录您的行程轨迹',
        ),
      ),
      http: bg.HttpConfig(
        url: 'https://your-server.example.com/api/locations',
        batchSync: true,
        autoSync: true,
      ),
    ),
  );

  await bg.BackgroundGeolocation.requestPermission();
  await bg.BackgroundGeolocation.start();
}
```

## 平台配置与协议文档

- **OpenHarmony（鸿蒙）接入指南**：详见 [help/INSTALL-OHOS.md](help/INSTALL-OHOS.md)。
- **后端接口对接规范（HTTP 上报 / Token 刷新 / JSON RPC）**：详见 [help/HTTP-PROTOCOL.md](help/HTTP-PROTOCOL.md)。
- **Android**：插件已自动声明定位、后台定位、前台服务与开机广播权限。
- **iOS**：请在宿主工程 `Info.plist` 中配置 `NSLocationWhenInUseUsageDescription`、`NSLocationAlwaysAndWhenInUseUsageDescription`、`NSMotionUsageDescription` 以及 `UIBackgroundModes` -> `location`。
