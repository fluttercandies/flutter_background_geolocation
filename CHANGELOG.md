# 更新日志

## 1.0.0

- 首次发布跨平台后台定位插件 `background_geolocation`（包名前缀 `com.fluttercandies`）。
- 完整支持 **Android**（纯 Java，GMS FusedLocation 优先 + AOSP LocationManager 自动降级）、**iOS**（纯 Objective-C，CoreLocation + CoreMotion）与 **OpenHarmony**（纯 ArkTS，`@ohos.*` 标准 API，零 HMS `@kit.*` 依赖）。
- 内置移动/静止双态机、弹性 `distanceFilter`、1D 自适应 Kalman 滤波与里程表管线、空间滑窗无限地理围栏、Welzl 最小包围圆 + 16 点精度圆射线法多边形围栏、SQLite 离线队列、HTTP 批量同步与 401/403 令牌刷新、服务端 JSON RPC 与 Headless 后台执行。
- 提供纯中文多端示例工程与完整单元测试。
