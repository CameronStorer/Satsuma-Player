package com.finsuma.satsuma;

import android.bluetooth.BluetoothClass;
import android.bluetooth.BluetoothDevice;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;
import android.view.KeyEvent;

import com.ryanheise.audioservice.AudioServicePlugin;

import java.util.concurrent.atomic.AtomicBoolean;

/** "Play when headphones or a car connect", as in the 1.2 Android app: when a Bluetooth device
 *  connects and becomes the audio output, send a Play press. With the app closed, it also starts
 *  the app's Flutter engine and leaves a note (flutter.bluetoothPlayAt), so the app plays the
 *  queue it had last once it is loaded, even if the Play press came before it was ready.
 *  Asking a moment after the connection means Satsuma Player gets audio focus after any app
 *  that started on connect.
 *  Setting: "Play when Bluetooth connects" (flutter.bluetoothAutoPlay). */
public class BluetoothAutoPlay extends BroadcastReceiver {
    private static final int CHECK_EVERY_MS = 1000, MAX_CHECKS = 20; // cars can take a while; a background broadcast may run ~60 s
    private static final AtomicBoolean waiting = new AtomicBoolean(false); // a car reports several connections

    static boolean enabled(Context context) {
        return context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getBoolean("flutter.bluetoothAutoPlay", true);
    }

    /** Watches, keyboards and other non-audio devices never become the audio output. */
    private static boolean maybeAudio(Intent intent) {
        BluetoothDevice device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE);
        if (device == null) return true;
        try {
            BluetoothClass c = device.getBluetoothClass();
            if (c == null) return true;
            int major = c.getMajorDeviceClass();
            return major == BluetoothClass.Device.Major.AUDIO_VIDEO || major == BluetoothClass.Device.Major.UNCATEGORIZED;
        } catch (SecurityException e) {
            return true; // no permission: the audio output check below decides
        }
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        if (!BluetoothDevice.ACTION_ACL_CONNECTED.equals(intent.getAction())) return;
        Context app = context.getApplicationContext();
        if (!enabled(app)) return;
        AudioManager audio = app.getSystemService(AudioManager.class);
        if (!maybeAudio(intent) || audio.isMusicActive()) return;
        if (!waiting.compareAndSet(false, true)) return;

        PendingResult pending = goAsync();
        Handler handler = new Handler(Looper.getMainLooper());
        int[] checks = {0};
        Runnable check = new Runnable() {
            @Override
            public void run() {
                checks[0]++;
                boolean bluetoothOut = false;
                for (AudioDeviceInfo d : audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                    int t = d.getType();
                    if (t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == 26 /* BLE_HEADSET */ || t == 27 /* BLE_SPEAKER */) bluetoothOut = true;
                }
                if (bluetoothOut) {
                    handler.postDelayed(() -> {
                        if (!audio.isMusicActive()) play(app);
                        waiting.set(false);
                        pending.finish();
                    }, 1500);
                } else if (checks[0] < MAX_CHECKS) {
                    handler.postDelayed(this, CHECK_EVERY_MS);
                } else {
                    waiting.set(false);
                    pending.finish();
                }
            }
        };
        handler.postDelayed(check, CHECK_EVERY_MS);
    }

    private static void play(Context context) {
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).edit()
                .putLong("flutter.bluetoothPlayAt", System.currentTimeMillis()).apply();
        try {
            AudioServicePlugin.getFlutterEngine(context); // starts the app's Dart side if it isn't running
        } catch (RuntimeException e) {
            // The Play press below still works when the app is running.
        }
        for (int action : new int[] {KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP}) {
            Intent press = new Intent(Intent.ACTION_MEDIA_BUTTON)
                    .setClass(context, com.ryanheise.audioservice.MediaButtonReceiver.class)
                    .putExtra(Intent.EXTRA_KEY_EVENT, new KeyEvent(action, KeyEvent.KEYCODE_MEDIA_PLAY));
            context.sendBroadcast(press);
        }
    }
}
