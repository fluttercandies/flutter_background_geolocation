import abilityAccessCtrl, { Permissions } from '@ohos.abilityAccessCtrl';
import bundleManager from '@ohos.bundle.bundleManager';
import common from '@ohos.app.ability.common';
import deviceInfo from '@ohos.deviceInfo';
import batteryInfo from '@ohos.batteryInfo';
import power from '@ohos.power';
import geoLocationManager from '@ohos.geoLocationManager';
import sensor from '@ohos.sensor';
import notificationManager from '@ohos.notificationManager';
import Want from '@ohos.app.ability.Want';
import { EventBus, EventName } from '../EventBus';

export const AUTH_STATUS_NOT_DETERMINED = 0;
export const AUTH_STATUS_RESTRICTED = 1;
export const AUTH_STATUS_DENIED = 2;
export const AUTH_STATUS_ALWAYS = 3;
export const AUTH_STATUS_WHEN_IN_USE = 4;
export const AUTH_STATUS_DENIED_ALWAYS = 5;

export const ACCURACY_AUTH_FULL = 0;
export const ACCURACY_AUTH_REDUCED = 1;

/**
 * Pure @ohos.* system services: permissions, provider state, device info, battery, power save, sensors, notifications.
 */
export class SystemServices {
  private context: common.Context | null = null;
  private uiContext: common.UIAbilityContext | null = null;
  private isListeningProvider: boolean = false;
  private providerCallback: ((enabled: boolean) => void) | null = null;
  private notificationIdSeq: number = 5000;

  setContext(context: common.Context): void {
    this.context = context;
  }

  setUIAbilityContext(uiContext: common.UIAbilityContext | null): void {
    this.uiContext = uiContext;
  }

  startProviderMonitoring(): void {
    if (this.isListeningProvider) {
      return;
    }
    this.isListeningProvider = true;
    this.providerCallback = (_enabled: boolean) => {
      this.getProviderState().then((state: Map<string, Object>) => {
        EventBus.getInstance().emit(EventName.PROVIDERCHANGE, state);
      }).catch(() => {});
    };
    try {
      geoLocationManager.on('locationEnabledChange', this.providerCallback);
    } catch (_e) {
      this.isListeningProvider = false;
    }
  }

  stopProviderMonitoring(): void {
    if (!this.isListeningProvider) {
      return;
    }
    this.isListeningProvider = false;
    try {
      if (this.providerCallback) {
        geoLocationManager.off('locationEnabledChange', this.providerCallback);
      }
    } catch (_e) {
      // Ignore
    }
    this.providerCallback = null;
  }

  isLocationEnabled(): boolean {
    try {
      return geoLocationManager.isLocationEnabled();
    } catch (_e) {
      return false;
    }
  }

  async checkPermission(permission: Permissions): Promise<boolean> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const bundleInfo = await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId = bundleInfo.appInfo.accessTokenId;
      const status = await atManager.checkAccessToken(tokenId, permission);
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (_e) {
      return false;
    }
  }

  async getLocationAuthorizationStatus(): Promise<number> {
    const hasBg = await this.checkPermission('ohos.permission.LOCATION_IN_BACKGROUND');
    const hasFine = await this.checkPermission('ohos.permission.LOCATION');
    const hasApprox = await this.checkPermission('ohos.permission.APPROXIMATELY_LOCATION');
    if (hasBg && (hasFine || hasApprox)) {
      return AUTH_STATUS_ALWAYS;
    }
    if (hasFine || hasApprox) {
      return AUTH_STATUS_WHEN_IN_USE;
    }
    return AUTH_STATUS_DENIED;
  }

  async getAccuracyAuthorization(): Promise<number> {
    const hasFine = await this.checkPermission('ohos.permission.LOCATION');
    return hasFine ? ACCURACY_AUTH_FULL : ACCURACY_AUTH_REDUCED;
  }

  async getProviderState(): Promise<Map<string, Object>> {
    const enabled = this.isLocationEnabled();
    const status = await this.getLocationAuthorizationStatus();
    const accuracyAuth = await this.getAccuracyAuthorization();
    const m = new Map<string, Object>();
    m.set('enabled', enabled);
    m.set('status', status);
    m.set('gps', enabled);
    m.set('network', enabled);
    m.set('accuracyAuthorization', accuracyAuth);
    return m;
  }

  async requestPermission(permissionSelector?: string): Promise<number> {
    if (permissionSelector === 'motion') {
      return this.requestMotionPermission();
    }
    if (!this.uiContext) {
      return this.getLocationAuthorizationStatus();
    }
    const atManager = abilityAccessCtrl.createAtManager();
    const perms: Array<Permissions> = [
      'ohos.permission.APPROXIMATELY_LOCATION',
      'ohos.permission.LOCATION'
    ];
    try {
      await atManager.requestPermissionsFromUser(this.uiContext, perms);
      // Background location must be requested after foreground permission is granted on OpenHarmony.
      const hasFg = await this.checkPermission('ohos.permission.LOCATION') ||
        await this.checkPermission('ohos.permission.APPROXIMATELY_LOCATION');
      const hasBg = await this.checkPermission('ohos.permission.LOCATION_IN_BACKGROUND');
      if (hasFg && !hasBg) {
        try {
          await atManager.requestPermissionOnSetting(this.uiContext, ['ohos.permission.LOCATION_IN_BACKGROUND']);
        } catch (_e) {
          // User may decline Always background location in settings dialog.
        }
      }
    } catch (_e) {
      // Fall through to inspect granted state.
    }
    const status = await this.getLocationAuthorizationStatus();
    const state = await this.getProviderState();
    EventBus.getInstance().emit(EventName.PROVIDERCHANGE, state);
    return status;
  }

  private async requestMotionPermission(): Promise<number> {
    if (!this.uiContext) {
      const granted = await this.checkPermission('ohos.permission.ACTIVITY_MOTION');
      return granted ? AUTH_STATUS_ALWAYS : AUTH_STATUS_DENIED;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      await atManager.requestPermissionsFromUser(this.uiContext, ['ohos.permission.ACTIVITY_MOTION']);
    } catch (_e) {
      // Ignore
    }
    const granted = await this.checkPermission('ohos.permission.ACTIVITY_MOTION');
    return granted ? AUTH_STATUS_ALWAYS : AUTH_STATUS_DENIED;
  }

  async showAppSettings(): Promise<boolean> {
    if (!this.uiContext) {
      return false;
    }
    try {
      const bundleName = this.uiContext.abilityInfo.bundleName;
      const want: Want = {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: {
          'pushParams': bundleName
        }
      };
      await this.uiContext.startAbility(want);
      return true;
    } catch (_e) {
      return false;
    }
  }

  isPowerSaveMode(): boolean {
    try {
      const mode = power.getPowerMode();
      return mode === power.DevicePowerMode.MODE_POWER_SAVE ||
        mode === power.DevicePowerMode.MODE_EXTREME_POWER_SAVE;
    } catch (_e) {
      return false;
    }
  }

  getBatteryMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    try {
      const soc = batteryInfo.batterySOC;
      const level = soc >= 0 ? Math.min(1.0, Math.max(0.0, soc / 100.0)) : -1.0;
      const state = batteryInfo.chargingStatus;
      const isCharging = state === batteryInfo.BatteryChargeState.ENABLE ||
        state === batteryInfo.BatteryChargeState.FULL;
      m.set('level', level);
      m.set('is_charging', isCharging);
    } catch (_e) {
      m.set('level', -1.0);
      m.set('is_charging', false);
    }
    return m;
  }

  getDeviceInfoMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('model', deviceInfo.marketName || deviceInfo.productModel || 'OpenHarmony');
    m.set('manufacturer', deviceInfo.manufacture || 'OpenHarmony');
    m.set('version', deviceInfo.osFullName || String(deviceInfo.sdkApiVersion));
    m.set('platform', 'ohos');
    m.set('framework', 'Flutter');
    return m;
  }

  async getSensorsMap(): Promise<Map<string, Object>> {
    let hasAccel = false;
    let hasGyro = false;
    let hasMag = false;
    let hasMotion = false;
    try {
      const list = await sensor.getSensorList();
      for (let i = 0; i < list.length; i++) {
        const id = list[i].sensorId;
        if (id === sensor.SensorId.ACCELEROMETER) {
          hasAccel = true;
        } else if (id === sensor.SensorId.GYROSCOPE) {
          hasGyro = true;
        } else if (id === sensor.SensorId.MAGNETIC_FIELD) {
          hasMag = true;
        } else if (id === sensor.SensorId.PEDOMETER_DETECTION || id === sensor.SensorId.PEDOMETER) {
          hasMotion = true;
        }
      }
    } catch (_e) {
      // Sensor list unavailable
    }
    const m = new Map<string, Object>();
    m.set('platform', 'ohos');
    m.set('accelerometer', hasAccel);
    m.set('gyroscope', hasGyro);
    m.set('magnetometer', hasMag);
    m.set('significant_motion', hasMotion || hasAccel);
    return m;
  }

  async postDebugNotification(title: string, text: string): Promise<void> {
    try {
      this.notificationIdSeq += 1;
      const req: notificationManager.NotificationRequest = {
        id: this.notificationIdSeq,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: title,
            text: text
          }
        }
      };
      await notificationManager.publish(req);
    } catch (_e) {
      // Notification permission might not be granted; ignore debug alerts.
    }
  }
}
