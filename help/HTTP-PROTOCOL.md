# 后端接口对接规范（HTTP 上报 / Token 刷新 / JSON RPC）

`background_geolocation` 的原生层内置了**离线优先（Offline-first）** HTTP 同步引擎，确保应用在锁屏、退至后台或弱网/断网场景下仍能可靠地将位置与围栏数据上传至**业务方自己的服务器**。

> **完全可选**：如果不配置 `HttpConfig(url: ...)`（或留空），原生层不会发起任何网络请求，所有数据仅保存在本地 SQLite 并回调至 Dart `onLocation` / `onGeofence`。

---

## 1. 整体同步流程

1. 定位或围栏触发后，原生引擎先将记录写入本地 SQLite 队列。
2. 当满足 `autoSync: true` 且未同步记录数达到 `autoSyncThreshold`（默认 `0`，即来一条传一条）时，原生层锁定待传批次并发起 HTTP 请求（若 `disableAutoSyncOnCellular: true`，仅在 Wi-Fi 下自动触发）。
3. **成功判定**：服务端返回任意 `2xx`（`200–299`）即视为成功，原生层立即删除该批 SQLite 记录，并检查响应体中是否携带服务端 RPC 指令。
4. **失败重试**：网络异常或返回非 `2xx`（如 `500` / `503`）时，原生层解锁记录并保留在 SQLite 中，待网络恢复、下次定位或手动调用 `BackgroundGeolocation.sync()` 时自动续传。

---

## 2. 位置与围栏上报接口

### 2.1 请求方法与请求头

- **Method**：由 `HttpConfig.method` 控制，默认 `POST`，可选 `PUT`。
- **Content-Type**：`application/json; charset=utf-8`。
- **自定义 Header**：透传 `HttpConfig.headers` 中的全部键值。
- **鉴权 Header**（配置 `AuthorizationConfig.accessToken` 后自动注入）：
  - `strategy: 'JWT'`（默认）：`Authorization: Bearer <accessToken>`
  - `strategy: 'SAS'`：`Authorization: SharedAccessSignature <accessToken>`

### 2.2 请求体格式（取决于 `batchSync` 与 `rootProperty`）

#### 场景 A：单条上报（默认 `batchSync: false`, `rootProperty: 'location'`）
`HttpConfig.params` 会作为顶层附加字段与 `location` 同级合并：

```json
{
  "device_id": "veh-1024",
  "location": {
    "uuid": "5DFE299C-A70A-4171-A4EA-5FC4703F0AE1",
    "timestamp": "2026-12-15T09:32:26Z",
    "age": 42,
    "event": "",
    "is_moving": true,
    "odometer": 1248.6,
    "odometer_error": 4.2,
    "mock": false,
    "coords": {
      "latitude": 29.558717,
      "longitude": 106.231182,
      "accuracy": 4.4,
      "altitude": 296.5,
      "ellipsoidal_altitude": 257.1,
      "altitude_accuracy": 30.0,
      "speed": 3.2,
      "speed_accuracy": 0.5,
      "heading": 90.0,
      "heading_accuracy": 5.0
    },
    "activity": {
      "type": "walking",
      "confidence": 95
    },
    "battery": {
      "level": 0.95,
      "is_charging": false
    },
    "extras": {
      "order_id": "ORD-20261215"
    }
  }
}
```

当由地理围栏触发时，`event` 为 `"geofence"`，且附带 `geofence` 对象：

```json
{
  "event": "geofence",
  "geofence": {
    "identifier": "warehouse_a",
    "action": "ENTER",
    "timestamp": "2026-12-15T09:32:40Z",
    "extras": { "zone": "north" }
  }
}
```

#### 场景 B：批量上报（`batchSync: true`, `rootProperty: 'location'`）
每批最多发送 `maxBatchSize` 条（默认 `-1` 表示不限制），此时 `rootProperty` 对应的值为数组：

```json
{
  "device_id": "veh-1024",
  "location": [
    { "uuid": "...", "coords": { "...": "..." } },
    { "uuid": "...", "coords": { "...": "..." } }
  ]
}
```

#### 场景 C：无外层包装（`rootProperty: '.'`）
- `batchSync: true`：请求体直接是 JSON 数组 `[ { ... }, { ... } ]`。
- `batchSync: false`：请求体直接是单条位置 JSON 对象（与 `HttpConfig.params` 顶层扁平合并）。

#### 场景 D：自定义上报字段模板（`PersistenceConfig.locationTemplate` / `geofenceTemplate`）
如需压缩流量或兼容既有后端 Schema，可配置自定义 JSON 模板（支持 `<%= latitude %>`、`<%= longitude %>`、`<%= accuracy %>`、`<%= speed %>`、`<%= heading %>`、`<%= altitude %>`、`<%= timestamp %>` 等占位符）。

### 2.3 服务端响应约定

- **成功**：返回 HTTP `200`（或任意 `2xx`），响应体可为空或任意 JSON；客户端会触发 `onHttp(HttpEvent(success: true, status: 200, responseText: ...))`。
- **鉴权失效**：返回 HTTP `401` 或 `403`（若已配置 `AuthorizationConfig.refreshUrl`，客户端会自动执行令牌刷新并重试本次批次）。
- **服务异常**：返回 `4xx` / `5xx`，本地数据不删除，稍后重试。

---

## 3. `401 / 403` 自动令牌刷新协议

### 3.1 客户端配置

```dart
await BackgroundGeolocation.ready(
  const Config(
    http: HttpConfig(
      url: 'https://api.example.com/v1/locations',
      batchSync: true,
      autoSync: true,
    ),
    authorization: AuthorizationConfig(
      strategy: 'JWT',
      accessToken: '<初始 access_token>',
      refreshToken: '<初始 refresh_token>',
      refreshUrl: 'https://api.example.com/v1/auth/refresh',
      refreshPayload: <String, dynamic>{
        'refresh_token': '{refreshToken}',
      },
      refreshHeaders: <String, String>{
        'X-Client': 'mobile',
      },
    ),
  ),
);
```

### 3.2 刷新请求格式

当上报收到 `401` 或 `403` 且未在本次批次重试过时，原生层向 `refreshUrl` 发起 `POST` JSON 请求：
- 若未配置 `refreshPayload`，默认请求体为：`{"refresh_token": "<refreshToken>"}`。
- 若配置了 `refreshPayload` / `refreshHeaders`，其中的 `{refreshToken}` 与 `{accessToken}` 会自动替换为当前令牌值。

### 3.3 刷新响应格式

服务端返回 `2xx` JSON，支持下划线或驼峰字段名：

```json
{
  "access_token": "eyJhbGciOi...",
  "refresh_token": "def50200...",
  "expires_in": 3600
}
```

- 字段兼容：`access_token` / `accessToken`（必填）、`refresh_token` / `refreshToken`（可选，未返回则保留旧值）、`expires` / `expires_in`（可选）。
- 刷新成功后：原生层持久化新令牌、触发 Dart `onAuthorization` 事件，并**自动用新令牌重发刚才失败的那批位置数据**。

---

## 4. 服务端 JSON RPC 远程控制协议

业务服务器可在任意一次 `2xx` 定位上报响应体中返回 `background_geolocation` 指令数组，原生引擎收到后会按顺序在后台静默执行：

```json
{
  "ok": true,
  "background_geolocation": [
    ["setConfig", { "geolocation": { "distanceFilter": 20 } }],
    ["changePace", false]
  ]
}
```

### 支持的指令清单

| 指令名 | 参数 | 行为说明 |
| --- | --- | --- |
| `setConfig` | `Object`（配置对象） | 动态热更新配置（支持复合分组或扁平键） |
| `start` | 无 | 启动完整后台定位与围栏追踪 |
| `startGeofences` | 无 | 切换至低功耗仅围栏模式 |
| `stop` | 无 | 停止全部后台追踪与围栏监控 |
| `changePace` | `Boolean`（`true` 移动 / `false` 静止） | 远程切换运动状态；内置幂等守卫，目标状态与当前一致时不会重复触发上报 |
| `sync` | 无 | 立即强制触发一次队列同步 |
| `uploadLog` | `String`（日志上传 URL） | 打包本地原生 SQLite 诊断日志并 `POST` 上传至指定地址 |

---

## 5. 最小可运行联调后端示例（Python）

将以下脚本保存为 `mock_server.py` 并运行 `python3 mock_server.py`，即可本地联调批量上报、401 刷新与 JSON RPC：

```python
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length).decode("utf-8") if length else "{}"
        print(f"[POST {self.path}] Auth={self.headers.get('Authorization')} len={length}")

        if self.path == "/v1/auth/refresh":
            self._json(200, {
                "access_token": "new-demo-jwt-token",
                "refresh_token": "new-demo-refresh-token",
                "expires_in": 3600,
            })
            return

        # 演示：收到上报后返回 200（可按需附带 background_geolocation RPC 指令）
        data = json.loads(body)
        print("Payload preview:", str(data)[:300])
        self._json(200, {
            "ok": True,
            # 如需测试远程指令，取消下一行注释：
            # "background_geolocation": [["setConfig", {"geolocation": {"distanceFilter": 25}}]]
        })

    def _json(self, code, payload):
        raw = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

if __name__ == "__main__":
    print("Listening on http://0.0.0.0:18080")
    HTTPServer(("0.0.0.0", 18080), Handler).serve_forever()
```
