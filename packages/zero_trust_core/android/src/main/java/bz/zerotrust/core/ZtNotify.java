package bz.zerotrust.core;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.drawable.Icon;
import android.net.Uri;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Posts one notification the app described: for an alarm that fires
 * ({@link ZtAlarms}) and for Dart code running in the background
 * ({@link ZtBackgroundEngine}). The channel id, its name and the
 * notification id are always the app's own, so nothing changes on a phone
 * when an app moves its notifications here.
 *
 * Every notification is private on the lock screen (only [publicTitle],
 * or nothing, shows there), as in ZT Phone, Mail and Privacy.
 */
final class ZtNotify {
    static final int MAX_BUTTONS = 3;

    private ZtNotify() {}

    /** Whether the app may post: Android 13's permission, and not switched off. */
    static boolean allowed(Context context) {
        if (Build.VERSION.SDK_INT >= 33
                && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) {
            return false;
        }
        final NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return false;
        return Build.VERSION.SDK_INT < 24 || nm.areNotificationsEnabled();
    }

    /** Posts [spec] for Dart running in the background. */
    static boolean post(Context context, JSONObject spec) {
        return post(context, spec, null, null, 0L);
    }

    /** Posts the notification of the alarm [e]; [tapToken] rides on its tap. */
    static boolean post(Context context, JSONObject spec, ZtAlarmStore.Entry e, String tapToken) {
        return post(context, spec, e, tapToken, e.at);
    }

    /**
     * Posts [spec]. For an alarm [e], its id and payload ride on the
     * buttons, and [tapToken] on the tap (see ZtAlarms.takeOpened). False
     * when the app may not post, or [spec] is unusable.
     */
    private static boolean post(Context context, JSONObject spec, ZtAlarmStore.Entry e,
            String tapToken, long when) {
        final String alarmId = e == null ? null : e.id;
        final String payload = e == null ? null : e.payload;
        if (spec == null || !allowed(context)) return false;
        final NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return false;
        final String channelId = spec.optString("channelId");
        final int id = spec.optInt("id", Integer.MIN_VALUE);
        if (channelId.isEmpty() || id == Integer.MIN_VALUE) return false;
        final String importance = spec.optString("importance", "default");
        if (Build.VERSION.SDK_INT >= 26) {
            final NotificationChannel channel = new NotificationChannel(
                    channelId, spec.optString("channelName", channelId), channelImportance(importance));
            final String description = spec.optString("channelDescription");
            if (!description.isEmpty()) channel.setDescription(description);
            channel.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
            // Only the name and description change on an existing channel;
            // what the person set for it stays.
            nm.createNotificationChannel(channel);
        }
        final int icon = iconFor(context, spec.optString("smallIcon"));
        final Notification.Builder b = builder(context, channelId)
                .setSmallIcon(icon)
                .setContentTitle(spec.optString("title"))
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE);
        final String text = spec.optString("text");
        if (!text.isEmpty()) {
            b.setContentText(text);
            b.setStyle(new Notification.BigTextStyle().bigText(text));
        }
        if (when > 0) {
            b.setWhen(when);
            b.setShowWhen(true);
        }
        if (Build.VERSION.SDK_INT < 26) b.setPriority(legacyPriority(importance));
        final String category = category(spec.optString("category"));
        if (category != null) b.setCategory(category);

        final PendingIntent open = openIntent(context, spec, id, tapToken);
        if (open != null) {
            b.setContentIntent(open);
            if (spec.optBoolean("fullScreen") && mayUseFullScreen(context, nm)) {
                b.setFullScreenIntent(open, true);
            }
        }
        final String publicTitle = spec.optString("publicTitle");
        if (!publicTitle.isEmpty()) {
            b.setPublicVersion(builder(context, channelId)
                    .setSmallIcon(icon)
                    .setContentTitle(publicTitle)
                    .build());
        }
        if (Build.VERSION.SDK_INT >= 23) addButtons(context, b, spec, id, alarmId, payload, icon);
        try {
            nm.notify(id, b.build());
            return true;
        } catch (RuntimeException ex) {
            // Notifications switched off a moment ago, or a bad icon.
            return false;
        }
    }

    @SuppressWarnings("deprecation")
    private static Notification.Builder builder(Context context, String channelId) {
        return Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(context, channelId)
                : new Notification.Builder(context);
    }

    private static PendingIntent openIntent(Context context, JSONObject spec, int id, String tapToken) {
        final String activity = spec.optString("activity");
        final Intent intent;
        if (!activity.isEmpty()) {
            intent = new Intent().setComponent(new ComponentName(context.getPackageName(), activity));
        } else {
            intent = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            // Before the first unlock the app's activities can't open yet.
            if (intent == null) return null;
        }
        final String action = spec.optString("openAction");
        if (!action.isEmpty()) intent.setAction(action);
        // Only a random token: another app can open this app with any
        // extras, so the id and payload of a tap come from this phone.
        if (tapToken != null) intent.putExtra(ZtAlarms.EXTRA_TAP, tapToken);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                | Intent.FLAG_ACTIVITY_CLEAR_TOP
                | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        // The notification id is the request code, so each notification's
        // tap is its own (a second one with the same id replaces it anyway).
        return PendingIntent.getActivity(context, id, intent, immutable());
    }

    private static void addButtons(Context context, Notification.Builder b, JSONObject spec,
            int id, String alarmId, String payload, int icon) {
        final JSONArray buttons = spec.optJSONArray("buttons");
        if (buttons == null) return;
        for (int i = 0; i < buttons.length() && i < MAX_BUTTONS; i++) {
            final JSONObject button = buttons.optJSONObject(i);
            if (button == null) continue;
            final String label = button.optString("label");
            final String receiver = button.optString("receiver");
            final String action = button.optString("action");
            if (label.isEmpty() || receiver.isEmpty() || action.isEmpty()) continue;
            final Intent intent = new Intent(action)
                    .setComponent(new ComponentName(context.getPackageName(), receiver))
                    // Android compares the data: each alarm's buttons are its own.
                    .setData(new Uri.Builder().scheme("ztcore").authority("notification")
                            .appendPath(Integer.toString(id))
                            .appendPath(alarmId == null ? "" : alarmId)
                            .appendPath(Integer.toString(i)).build())
                    .putExtra(ZtAlarms.EXTRA_NOTIFICATION_ID, id)
                    .putExtra(ZtAlarms.EXTRA_BUTTON, i);
            if (alarmId != null) {
                intent.putExtra(ZtAlarms.EXTRA_ID, alarmId);
                intent.putExtra(ZtAlarms.EXTRA_PAYLOAD, payload == null ? "" : payload);
            }
            final PendingIntent pi = PendingIntent.getBroadcast(context, id, intent, immutable());
            b.addAction(new Notification.Action.Builder(
                    Icon.createWithResource(context, icon), label, pi).build());
        }
    }

    private static boolean mayUseFullScreen(Context context, NotificationManager nm) {
        if (Build.VERSION.SDK_INT >= 34) return nm.canUseFullScreenIntent();
        if (Build.VERSION.SDK_INT >= 29) {
            return context.checkSelfPermission(Manifest.permission.USE_FULL_SCREEN_INTENT)
                    == PackageManager.PERMISSION_GRANTED;
        }
        return true;
    }

    static int immutable() {
        return PendingIntent.FLAG_UPDATE_CURRENT
                | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0);
    }

    /** A drawable (or mipmap) of the app by name; the app's icon otherwise. */
    static int iconFor(Context context, String name) {
        if (name != null && !name.isEmpty()) {
            int res = context.getResources().getIdentifier(name, "drawable", context.getPackageName());
            if (res == 0) {
                res = context.getResources().getIdentifier(name, "mipmap", context.getPackageName());
            }
            if (res != 0) return res;
        }
        final int appIcon = context.getApplicationInfo().icon;
        return appIcon != 0 ? appIcon : android.R.drawable.ic_popup_reminder;
    }

    private static int channelImportance(String importance) {
        switch (importance) {
            case "min": return NotificationManager.IMPORTANCE_MIN;
            case "low": return NotificationManager.IMPORTANCE_LOW;
            case "high": return NotificationManager.IMPORTANCE_HIGH;
            case "max": return NotificationManager.IMPORTANCE_MAX;
            default: return NotificationManager.IMPORTANCE_DEFAULT;
        }
    }

    @SuppressWarnings("deprecation")
    private static int legacyPriority(String importance) {
        switch (importance) {
            case "min": return Notification.PRIORITY_MIN;
            case "low": return Notification.PRIORITY_LOW;
            case "high": return Notification.PRIORITY_HIGH;
            case "max": return Notification.PRIORITY_MAX;
            default: return Notification.PRIORITY_DEFAULT;
        }
    }

    private static String category(String name) {
        switch (name) {
            case "alarm": return Notification.CATEGORY_ALARM;
            case "reminder": return Build.VERSION.SDK_INT >= 23 ? Notification.CATEGORY_REMINDER : null;
            case "event": return Notification.CATEGORY_EVENT;
            case "message": return Notification.CATEGORY_MESSAGE;
            case "email": return Notification.CATEGORY_EMAIL;
            case "status": return Notification.CATEGORY_STATUS;
            default: return null;
        }
    }
}
