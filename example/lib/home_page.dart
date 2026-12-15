import 'dart:math' as math;

import 'package:background_geolocation/background_geolocation.dart' as bg;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class _LogEntry {
  const _LogEntry({
    required this.time,
    required this.tag,
    required this.summary,
  });

  final String time;
  final String tag;
  final String summary;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final MapController _mapController = MapController();
  final List<LatLng> _trackPoints = <LatLng>[];
  final List<bg.Geofence> _geofences = <bg.Geofence>[];
  final Set<String> _enteredGeofences = <String>{};
  final List<_LogEntry> _events = <_LogEntry>[];

  int _tabIndex = 0;
  bool _enabled = false;
  bool _isMoving = false;
  double _odometer = 0.0;
  int _queuedCount = 0;
  String _activityLabel = 'unknown (100%)';
  bg.Location? _lastLocation;
  bg.ProviderChangeEvent? _providerState;
  bg.DeviceInfo? _deviceInfo;
  bg.Sensors? _sensors;
  String _httpUrl = '';
  bool _batchSync = true;
  double _distanceFilter = 10.0;

  @override
  void initState() {
    super.initState();
    _initGeolocation();
  }

  @override
  void dispose() {
    bg.BackgroundGeolocation.removeListeners();
    super.dispose();
  }

  String _nowHms() {
    final DateTime now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  void _pushEvent(String tag, String summary) {
    if (!mounted) return;
    setState(() {
      _events.insert(
        0,
        _LogEntry(time: _nowHms(), tag: tag, summary: summary),
      );
      if (_events.length > 200) {
        _events.removeRange(200, _events.length);
      }
    });
  }

  Future<void> _initGeolocation() async {
    bg.BackgroundGeolocation.onLocation((bg.Location loc) {
      _handleLocation(loc, tag: '定位');
    }, (Object err) {
      _pushEvent('定位异常', '$err');
    });

    bg.BackgroundGeolocation.onMotionChange((bg.Location loc) {
      if (mounted) setState(() => _isMoving = loc.isMoving);
      _handleLocation(
        loc,
        tag: loc.isMoving ? '开始移动' : '进入静止',
      );
    });

    bg.BackgroundGeolocation.onActivityChange((bg.ActivityChangeEvent event) {
      if (mounted) {
        setState(() {
          _activityLabel = '${event.activity} (${event.confidence}%)';
        });
      }
      _pushEvent('活动识别', '${event.activity} (${event.confidence}%)');
    });

    bg.BackgroundGeolocation.onProviderChange((bg.ProviderChangeEvent event) {
      if (mounted) setState(() => _providerState = event);
      _pushEvent(
        '定位服务',
        '可用=${event.enabled}, 授权=${event.status.name}, 精度=${event.accuracyAuthorization.name}',
      );
    });

    bg.BackgroundGeolocation.onGeofence((bg.GeofenceEvent event) {
      if (mounted) {
        setState(() {
          if (event.action == 'ENTER' || event.action == 'DWELL') {
            _enteredGeofences.add(event.identifier);
          } else if (event.action == 'EXIT') {
            _enteredGeofences.remove(event.identifier);
          }
        });
      }
      _pushEvent('地理围栏', '${event.action} · ${event.identifier}');
      bg.Logger.info('[Example] Geofence ${event.action} ${event.identifier}');
    });

    bg.BackgroundGeolocation.onHttp((bg.HttpEvent event) {
      _pushEvent(
        'HTTP同步',
        '成功=${event.success}, 状态码=${event.status}',
      );
      _refreshCount();
    });

    bg.BackgroundGeolocation.onHeartbeat((bg.HeartbeatEvent event) {
      _pushEvent(
        '后台心跳',
        '${event.location.coords.latitude.toStringAsFixed(5)}, '
            '${event.location.coords.longitude.toStringAsFixed(5)}',
      );
    });

    bg.BackgroundGeolocation.onEnabledChange((bool enabled) {
      if (mounted) setState(() => _enabled = enabled);
      _pushEvent('追踪状态', enabled ? '已开启' : '已停止');
    });

    final bg.State state = await bg.BackgroundGeolocation.ready(
      const bg.Config(
        reset: false,
        geolocation: bg.GeoConfig(
          desiredAccuracy: bg.DesiredAccuracy.high,
          distanceFilter: 10.0,
          stationaryRadius: 150.0,
          geofenceProximityRadius: 1000.0,
          geofenceInitialTriggerEntry: true,
          showsBackgroundLocationIndicator: true,
          pausesLocationUpdatesAutomatically: false,
        ),
        app: bg.AppConfig(
          stopOnTerminate: false,
          startOnBoot: true,
          enableHeadless: true,
          heartbeatInterval: 60,
          notification: bg.NotificationConfig(
            title: '后台定位运行中',
            text: '正在持续记录位置轨迹与地理围栏',
            channelName: '后台定位服务',
          ),
        ),
        http: bg.HttpConfig(
          autoSync: true,
          batchSync: true,
        ),
        persistence: bg.PersistenceConfig(
          persistMode: bg.PersistMode.all,
          maxDaysToPersist: 3,
        ),
        logger: bg.LoggerConfig(
          debug: true,
          logLevel: bg.LogLevel.verbose,
        ),
      ),
    );

    final List<bg.Geofence> existingFences =
        await bg.BackgroundGeolocation.geofences;
    final bg.ProviderChangeEvent provider =
        await bg.BackgroundGeolocation.providerState;
    final bg.DeviceInfo info = await bg.BackgroundGeolocation.deviceInfo;
    final bg.Sensors sensors = await bg.BackgroundGeolocation.sensors;
    final int count = await bg.BackgroundGeolocation.count;

    if (!mounted) return;
    setState(() {
      _enabled = state.enabled;
      _isMoving = state.isMoving;
      _odometer = state.odometer;
      _httpUrl = state.http.url ?? '';
      _batchSync = state.http.batchSync ?? true;
      _distanceFilter = state.geolocation.distanceFilter ?? 10.0;
      _providerState = provider;
      _deviceInfo = info;
      _sensors = sensors;
      _queuedCount = count;
      _geofences
        ..clear()
        ..addAll(existingFences);
    });
    _pushEvent('引擎就绪', 'enabled=${state.enabled}, 已有围栏=${existingFences.length}');
  }

  void _handleLocation(bg.Location loc, {required String tag}) {
    final LatLng point = LatLng(loc.coords.latitude, loc.coords.longitude);
    if (!mounted) return;
    setState(() {
      _lastLocation = loc;
      _odometer = loc.odometer;
      if (point.latitude != 0 || point.longitude != 0) {
        _trackPoints.add(point);
        if (_trackPoints.length > 500) {
          _trackPoints.removeAt(0);
        }
      }
    });
    if (point.latitude != 0 || point.longitude != 0) {
      try {
        _mapController.move(point, math.max(_mapController.camera.zoom, 15.5));
      } catch (_) {
        // 地图尚未挂载完成时忽略
      }
    }
    _pushEvent(
      tag,
      '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)} '
      '(±${loc.coords.accuracy.toStringAsFixed(1)}m)',
    );
    _refreshCount();
  }

  Future<void> _refreshCount() async {
    final int count = await bg.BackgroundGeolocation.count;
    if (mounted) setState(() => _queuedCount = count);
  }

  Future<void> _toggleEnabled(bool value) async {
    if (value) {
      await bg.BackgroundGeolocation.requestPermission();
      final bg.State st = await bg.BackgroundGeolocation.start();
      if (mounted) {
        setState(() {
          _enabled = st.enabled;
          _isMoving = st.isMoving;
        });
      }
    } else {
      final bg.State st = await bg.BackgroundGeolocation.stop();
      if (mounted) {
        setState(() {
          _enabled = st.enabled;
          _isMoving = st.isMoving;
        });
      }
    }
  }

  Future<void> _getCurrentPosition() async {
    try {
      final bg.Location loc = await bg.BackgroundGeolocation.getCurrentPosition(
        const bg.CurrentPositionOptions(
          timeout: 20,
          samples: 1,
          persist: true,
          extras: <String, dynamic>{'source': 'manual'},
        ),
      );
      _handleLocation(loc, tag: '单次定位');
    } catch (e) {
      _pushEvent('单次定位失败', '$e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('获取当前位置失败：$e')),
        );
      }
    }
  }

  Future<void> _togglePace() async {
    final bg.State st = await bg.BackgroundGeolocation.changePace(!_isMoving);
    if (mounted) {
      setState(() => _isMoving = st.isMoving);
    }
  }

  Future<void> _addCircularGeofence(LatLng center, {double radius = 200}) async {
    final String id = 'circle_${DateTime.now().millisecondsSinceEpoch % 10000}';
    final bg.Geofence fence = bg.Geofence(
      identifier: id,
      latitude: center.latitude,
      longitude: center.longitude,
      radius: radius,
      notifyOnEntry: true,
      notifyOnExit: true,
      notifyOnDwell: true,
      loiteringDelay: 10000,
    );
    await bg.BackgroundGeolocation.addGeofence(fence);
    final List<bg.Geofence> all = await bg.BackgroundGeolocation.geofences;
    if (!mounted) return;
    setState(() {
      _geofences
        ..clear()
        ..addAll(all);
    });
    _pushEvent('添加圆形围栏', '$id (半径 ${radius.toInt()}m)');
  }

  Future<void> _addPolygonGeofence(LatLng center) async {
    const double dLat = 0.0018;
    const double dLon = 0.0020;
    final String id = 'poly_${DateTime.now().millisecondsSinceEpoch % 10000}';
    final bg.Geofence fence = bg.Geofence(
      identifier: id,
      vertices: <List<double>>[
        <double>[center.latitude + dLat, center.longitude - dLon],
        <double>[center.latitude + dLat, center.longitude + dLon],
        <double>[center.latitude - dLat, center.longitude + dLon],
        <double>[center.latitude - dLat, center.longitude - dLon],
      ],
      notifyOnEntry: true,
      notifyOnExit: true,
    );
    await bg.BackgroundGeolocation.addGeofence(fence);
    final List<bg.Geofence> all = await bg.BackgroundGeolocation.geofences;
    if (!mounted) return;
    setState(() {
      _geofences
        ..clear()
        ..addAll(all);
    });
    _pushEvent('添加多边形围栏', '$id (4 顶点)');
  }

  Future<void> _showNativeLogDialog() async {
    final String text = await bg.Logger.getLog(
      const bg.SqlQuery(limit: 80, order: bg.SqlQuery.orderDesc),
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('原生诊断日志'),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: SingleChildScrollView(
            child: SelectableText(
              text.isEmpty ? '暂无日志记录' : text,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await bg.Logger.destroyLog();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('清空日志'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _showHttpConfigDialog() async {
    final TextEditingController urlCtrl = TextEditingController(text: _httpUrl);
    bool batch = _batchSync;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, void Function(void Function()) setLocal) {
          return AlertDialog(
            title: const Text('配置 HTTP 同步地址'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: '上报 URL（留空则仅本地存储）',
                    hintText: 'https://your-server.example.com/locations',
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用批量同步 (batchSync)'),
                  value: batch,
                  onChanged: (bool v) => setLocal(() => batch = v),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () async {
                  final String nextUrl = urlCtrl.text.trim();
                  await bg.BackgroundGeolocation.setConfig(
                    bg.Config(
                      http: bg.HttpConfig(
                        url: nextUrl,
                        batchSync: batch,
                        autoSync: true,
                      ),
                    ),
                  );
                  if (mounted) {
                    setState(() {
                      _httpUrl = nextUrl;
                      _batchSync = batch;
                    });
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('后台定位示例'),
        actions: <Widget>[
          Switch(value: _enabled, onChanged: _toggleEnabled),
          PopupMenuButton<String>(
            onSelected: (String action) async {
              switch (action) {
                case 'sync':
                  try {
                    final List<bg.Location> res =
                        await bg.BackgroundGeolocation.sync();
                    _pushEvent('手动同步', '完成，同步 ${res.length} 条');
                  } catch (e) {
                    _pushEvent('手动同步失败', '$e');
                  }
                  await _refreshCount();
                  break;
                case 'http':
                  await _showHttpConfigDialog();
                  break;
                case 'logs':
                  await _showNativeLogDialog();
                  break;
                case 'clear_fences':
                  await bg.BackgroundGeolocation.removeGeofences();
                  if (mounted) {
                    setState(() {
                      _geofences.clear();
                      _enteredGeofences.clear();
                    });
                  }
                  _pushEvent('地理围栏', '已清空全部围栏');
                  break;
                case 'clear_locs':
                  await bg.BackgroundGeolocation.destroyLocations();
                  if (mounted) setState(() => _trackPoints.clear());
                  await _refreshCount();
                  _pushEvent('位置缓存', '已清空 SQLite 缓存');
                  break;
              }
            },
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'http', child: Text('配置 HTTP 同步')),
              PopupMenuItem<String>(value: 'sync', child: Text('立即同步队列')),
              PopupMenuItem<String>(value: 'logs', child: Text('查看原生日志')),
              PopupMenuDivider(),
              PopupMenuItem<String>(
                value: 'clear_fences',
                child: Text('清空全部围栏'),
              ),
              PopupMenuItem<String>(
                value: 'clear_locs',
                child: Text('清空本地位置'),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: <Widget>[
          _buildMapTab(),
          _buildEventsTab(),
          _buildStatusTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (int i) => setState(() => _tabIndex = i),
        destinations: const <NavigationDestination>[
          NavigationDestination(icon: Icon(Icons.map_outlined), label: '地图与围栏'),
          NavigationDestination(icon: Icon(Icons.list_alt), label: '事件流'),
          NavigationDestination(icon: Icon(Icons.tune), label: '状态与配置'),
        ],
      ),
    );
  }

  Widget _buildMapTab() {
    final LatLng center = _lastLocation != null &&
            (_lastLocation!.coords.latitude != 0 ||
                _lastLocation!.coords.longitude != 0)
        ? LatLng(
            _lastLocation!.coords.latitude,
            _lastLocation!.coords.longitude,
          )
        : const LatLng(31.2304, 121.4737);

    final List<CircleMarker> circles = <CircleMarker>[];
    final List<Polygon> polygons = <Polygon>[];
    for (final bg.Geofence g in _geofences) {
      final bool entered = _enteredGeofences.contains(g.identifier);
      final Color baseColor = entered ? Colors.green : Colors.indigo;
      if (g.isPolygon && g.vertices != null) {
        polygons.add(
          Polygon(
            points: g.vertices!
                .map((List<double> v) => LatLng(v[0], v[1]))
                .toList(),
            color: baseColor.withValues(alpha: 0.22),
            borderColor: baseColor,
            borderStrokeWidth: 2,
            label: g.identifier,
          ),
        );
      } else if (g.latitude != null && g.longitude != null && g.radius != null) {
        circles.add(
          CircleMarker(
            point: LatLng(g.latitude!, g.longitude!),
            radius: g.radius!,
            useRadiusInMeter: true,
            color: baseColor.withValues(alpha: 0.20),
            borderColor: baseColor,
            borderStrokeWidth: 2,
          ),
        );
      }
    }

    return Stack(
      children: <Widget>[
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: 14.5,
            onLongPress: (_, LatLng latLng) => _addCircularGeofence(latLng),
          ),
          children: <Widget>[
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName:
                  'com.fluttercandies.background_geolocation.example',
            ),
            if (_trackPoints.length >= 2)
              PolylineLayer(
                polylines: <Polyline>[
                  Polyline(
                    points: _trackPoints,
                    color: const Color(0xFF1565C0),
                    strokeWidth: 4,
                  ),
                ],
              ),
            if (circles.isNotEmpty) CircleLayer(circles: circles),
            if (polygons.isNotEmpty) PolygonLayer(polygons: polygons),
            if (_lastLocation != null)
              MarkerLayer(
                markers: <Marker>[
                  Marker(
                    point: center,
                    width: 28,
                    height: 28,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1565C0),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(blurRadius: 6, color: Colors.black26),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text('状态：${_isMoving ? "移动中" : "静止"}'),
                  Text('里程：${(_odometer / 1000).toStringAsFixed(2)} km'),
                  Text('活动：$_activityLabel'),
                  Text('围栏：${_geofences.length}'),
                  Text('待同步：$_queuedCount'),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FloatingActionButton.small(
                heroTag: 'add_circle',
                tooltip: '在当前位置添加 200m 圆形围栏',
                onPressed: () => _addCircularGeofence(center),
                child: const Icon(Icons.radar),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'add_poly',
                tooltip: '在当前位置添加多边形围栏',
                onPressed: () => _addPolygonGeofence(center),
                child: const Icon(Icons.pentagon_outlined),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'locate',
                tooltip: '立即定位 (getCurrentPosition)',
                onPressed: _getCurrentPosition,
                child: const Icon(Icons.my_location),
              ),
              const SizedBox(height: 8),
              FloatingActionButton(
                heroTag: 'pace',
                tooltip: '切换移动/静止状态 (changePace)',
                backgroundColor: _isMoving ? Colors.redAccent : Colors.green,
                foregroundColor: Colors.white,
                onPressed: _togglePace,
                child: Icon(_isMoving ? Icons.pause : Icons.play_arrow),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEventsTab() {
    if (_events.isEmpty) {
      return const Center(child: Text('暂无事件，请开启右上角开关或点击立即定位'));
    }
    return ListView.separated(
      itemCount: _events.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int index) {
        final _LogEntry item = _events[index];
        return ListTile(
          dense: true,
          leading: Text(
            item.time,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          title: Text(item.tag, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(item.summary),
        );
      },
    );
  }

  Widget _buildStatusTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        ListTile(
          title: const Text('定位权限与服务'),
          subtitle: Text(
            _providerState == null
                ? '读取中...'
                : '服务可用=${_providerState!.enabled} · 授权=${_providerState!.status.name} · 精度=${_providerState!.accuracyAuthorization.name}',
          ),
          trailing: TextButton(
            onPressed: () => bg.BackgroundGeolocation.requestPermission(),
            child: const Text('申请权限'),
          ),
        ),
        const Divider(),
        ListTile(
          title: const Text('设备信息'),
          subtitle: Text(
            _deviceInfo == null
                ? '读取中...'
                : '${_deviceInfo!.manufacturer} ${_deviceInfo!.model} (${_deviceInfo!.platform} ${_deviceInfo!.version})',
          ),
        ),
        ListTile(
          title: const Text('硬件传感器'),
          subtitle: Text(
            _sensors == null
                ? '读取中...'
                : '加速度=${_sensors!.accelerometer} · 陀螺仪=${_sensors!.gyroscope} · 磁力计=${_sensors!.magnetometer}',
          ),
        ),
        const Divider(),
        ListTile(
          title: const Text('距离过滤 (distanceFilter)'),
          subtitle: Slider(
            min: 0,
            max: 100,
            divisions: 10,
            label: '${_distanceFilter.toInt()} m',
            value: _distanceFilter.clamp(0, 100),
            onChanged: (double v) => setState(() => _distanceFilter = v),
            onChangeEnd: (double v) {
              bg.BackgroundGeolocation.setConfig(
                bg.Config(geolocation: bg.GeoConfig(distanceFilter: v)),
              );
            },
          ),
        ),
        ListTile(
          title: const Text('HTTP 上报地址'),
          subtitle: Text(_httpUrl.isEmpty ? '未配置（仅本地 SQLite 缓存）' : _httpUrl),
          trailing: TextButton(
            onPressed: _showHttpConfigDialog,
            child: const Text('编辑'),
          ),
        ),
      ],
    );
  }
}
