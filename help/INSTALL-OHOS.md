# OpenHarmony（鸿蒙适配版 Flutter）接入指南

`background_geolocation` 的 OpenHarmony 原生端完全采用纯 ArkTS 与标准 `@ohos.*` 开源接口实现，**零 HMS / `@kit.*` 专有依赖**，兼容 OpenHarmony 与 HarmonyOS NEXT。

## 1. 环境要求

- OpenHarmony Flutter SDK（支持 `flutter build hap` / `flutter run -d <ohos-device>`）
- DevEco Studio / Command Line Tools（Hvigor + OHPM）
- OpenHarmony API 12+（推荐 API 17+，已在 HarmonyOS 真机端到端验证）

## 2. 宿主工程权限声明

在宿主工程 `ohos/entry/src/main/module.json5` 中声明以下权限与后台定位模式：

```json5
{
  "module": {
    "abilities": [
      {
        "name": "EntryAbility",
        "backgroundModes": ["location"]
      }
    ],
    "requestPermissions": [
      { "name": "ohos.permission.INTERNET" },
      { "name": "ohos.permission.GET_NETWORK_INFO" },
      {
        "name": "ohos.permission.APPROXIMATELY_LOCATION",
        "reason": "$string:location_reason",
        "usedScene": { "abilities": ["EntryAbility"], "when": "always" }
      },
      {
        "name": "ohos.permission.LOCATION",
        "reason": "$string:location_reason",
        "usedScene": { "abilities": ["EntryAbility"], "when": "always" }
      },
      {
        "name": "ohos.permission.LOCATION_IN_BACKGROUND",
        "reason": "$string:bg_location_reason",
        "usedScene": { "abilities": ["EntryAbility"], "when": "always" }
      },
      { "name": "ohos.permission.KEEP_BACKGROUND_RUNNING" },
      {
        "name": "ohos.permission.ACTIVITY_MOTION",
        "reason": "$string:motion_reason",
        "usedScene": { "abilities": ["EntryAbility"], "when": "always" }
      },
      { "name": "ohos.permission.ACCELEROMETER" }
    ]
  }
}
```

## 3. 两步权限授权说明

调用 `BackgroundGeolocation.requestPermission()` 时，插件内部通过 `@ohos.abilityAccessCtrl` 自动完成：
1. 首次弹出前台精确/模糊定位授权弹窗（`LOCATION` / `APPROXIMATELY_LOCATION`）；
2. 前台授予后，自动调用 `requestPermissionOnSetting` 引导用户开启「始终允许 / 允许后台访问」（`LOCATION_IN_BACKGROUND`）。

## 4. 构建与真机调试

```bash
cd example
flutter pub get
flutter build hap --debug
```

如在真机上安装调试，请在 DevEco Studio 中为 `example/ohos` 配置自动调试签名（签名配置由 `/.sign` 与 `build-profile.json5` 隔离，不纳入版本控制）。
