package com.finsuma.satsuma;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.view.KeyEvent;
import android.widget.RemoteViews;

/**
 * The home screen widget of the 1.2 Android app (compact 4x1): cover, title, artist, a progress
 * line and previous / play-pause / next. The app writes the song through the home_widget plugin;
 * the buttons send media button presses to the player service.
 */
public class SatsumaWidget extends AppWidgetProvider {
    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        SharedPreferences data = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE);
        String title = data.getString("title", null);
        boolean playing = data.getBoolean("playing", false);
        for (int id : ids) {
            RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.satsuma_widget);
            views.setTextViewText(R.id.title, title == null ? "Satsuma Player" : title);
            views.setTextViewText(R.id.subtitle, title == null ? "Nothing playing" : data.getString("artist", ""));
            views.setProgressBar(R.id.progress, 1000, data.getInt("progress", 0), false);
            Bitmap cover = null;
            String path = data.getString("cover", null);
            if (path != null) cover = BitmapFactory.decodeFile(path);
            if (cover != null) {
                views.setImageViewBitmap(R.id.album_art, cover);
            } else {
                views.setImageViewResource(R.id.album_art, R.mipmap.ic_launcher);
            }
            views.setImageViewResource(R.id.play, playing ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play);
            views.setOnClickPendingIntent(R.id.previous, button(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS));
            views.setOnClickPendingIntent(R.id.play, button(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE));
            views.setOnClickPendingIntent(R.id.next, button(context, KeyEvent.KEYCODE_MEDIA_NEXT));
            Intent open = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            if (open != null) {
                views.setOnClickPendingIntent(R.id.root, PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
            }
            manager.updateAppWidget(id, views);
        }
    }

    private static PendingIntent button(Context context, int keyCode) {
        Intent intent = new Intent(Intent.ACTION_MEDIA_BUTTON);
        intent.setComponent(new ComponentName(context, "com.ryanheise.audioservice.MediaButtonReceiver"));
        intent.putExtra(Intent.EXTRA_KEY_EVENT, new KeyEvent(KeyEvent.ACTION_DOWN, keyCode));
        return PendingIntent.getBroadcast(context, keyCode, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }
}
