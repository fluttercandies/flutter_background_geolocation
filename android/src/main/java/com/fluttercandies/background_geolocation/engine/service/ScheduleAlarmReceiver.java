package com.fluttercandies.background_geolocation.engine.service;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import com.fluttercandies.background_geolocation.engine.BGGeoEngine;

public final class ScheduleAlarmReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        BGGeoEngine engine = BGGeoEngine.getInstance(context.getApplicationContext());
        engine.scheduleManager.evaluateNow();
    }
}
