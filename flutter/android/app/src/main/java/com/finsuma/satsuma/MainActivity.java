package com.finsuma.satsuma;

import android.content.Context;
import android.net.wifi.WifiManager;

import androidx.annotation.NonNull;

import com.ryanheise.audioservice.AudioServiceActivity;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

/** audio_service's activity, plus a Wi-Fi multicast lock while the app looks for Chromecasts
 *  (Android drops multicast mDNS answers without one). */
public class MainActivity extends AudioServiceActivity {
    private WifiManager.MulticastLock lock;

    @Override
    protected void onCreate(android.os.Bundle saved) {
        super.onCreate(saved);
        // Android 12+ only tells apps about Bluetooth connections with this permission.
        if (android.os.Build.VERSION.SDK_INT >= 31 && BluetoothAutoPlay.enabled(this)
                && checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] {android.Manifest.permission.BLUETOOTH_CONNECT}, 7);
        }
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "satsuma/multicast").setMethodCallHandler((call, result) -> {
            try {
                if (lock == null) {
                    WifiManager wifi = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                    lock = wifi.createMulticastLock("satsuma-cast");
                    lock.setReferenceCounted(false);
                }
                if ("acquire".equals(call.method)) lock.acquire();
                else if (lock.isHeld()) lock.release();
                result.success(null);
            } catch (Exception e) {
                result.success(null); // no Wi-Fi: discovery just finds nothing
            }
        });
    }
}
