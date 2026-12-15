package com.fluttercandies.background_geolocation.engine.service;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import com.fluttercandies.background_geolocation.engine.BGEventBus;
import com.fluttercandies.background_geolocation.engine.BGGeoEngine;

/**
 * Restores tracking and scheduler after device reboot or app update.
 */
public final class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(final Context context, final Intent intent) {
        final String action = intent != null ? intent.getAction() : null;
        if (action == null) return;
        final PendingResult pending = goAsync();
        BGGeoEngine.getThreadPool().execute(() -> {
            try {
                BGGeoEngine engine = BGGeoEngine.getInstance(context.getApplicationContext());
                boolean isBoot = Intent.ACTION_BOOT_COMPLETED.equalsIgnoreCase(action);
                engine.config.didDeviceReboot = isBoot;
                BGEventBus.getInstance().emit(BGEventBus.BOOT, engine.config.toStateMap());

                if (engine.config.stopOnTerminate || !engine.config.startOnBoot) {
                    if (engine.config.enabled) {
                        engine.config.setEnabled(false);
                    }
                    return;
                }
                if (engine.config.schedulerEnabled && !engine.config.schedule.isEmpty()) {
                    engine.startSchedule();
                } else if (engine.config.enabled) {
                    engine.start();
                }
            } finally {
                pending.finish();
            }
        });
    }
}
