package bz.zerotrust.core;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.regex.Pattern;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Exact alarms by an app-chosen id, kept so they come back after a restart
 * or an app update. Brings together the copies in ZT Phone (call back
 * reminders), ZT Messages (scheduled texts) and ZT Clock (alarms).
 *
 * When an alarm fires it does one of three things the app chose when it
 * set it: posts a notification, sends an explicit broadcast to one of the
 * app's own receivers (with the app's own action), or runs a Dart
 * entrypoint in the background. Any Dart side that is running also hears
 * "fired".
 *
 * Nothing here runs in an app that never sets an alarm: the restart
 * receivers are off in the manifest and switched on by the first alarm.
 *
 * The extras below are what an app's own receiver gets.
 */
public final class ZtAlarms implements MethodChannel.MethodCallHandler {
    /** The id the app gave the alarm. */
    public static final String EXTRA_ID = "bz.zerotrust.extra.ALARM_ID";
    /** The app's payload, "" when none. */
    public static final String EXTRA_PAYLOAD = "bz.zerotrust.extra.ALARM_PAYLOAD";
    /** When the alarm was set for (ms since the epoch). */
    public static final String EXTRA_AT = "bz.zerotrust.extra.ALARM_AT";
    /** When it fired (ms since the epoch): later than EXTRA_AT after a restart. */
    public static final String EXTRA_FIRED_AT = "bz.zerotrust.extra.ALARM_FIRED_AT";
    /** On a notification button's broadcast: the notification's id. */
    public static final String EXTRA_NOTIFICATION_ID = "bz.zerotrust.extra.ALARM_NOTIFICATION_ID";
    /** On a notification button's broadcast: which button (0, 1, 2). */
    public static final String EXTRA_BUTTON = "bz.zerotrust.extra.ALARM_BUTTON";
    /** On the restart receiver's broadcast: boot, lockedBoot, updated,
     * exactAllowed, timeChanged or timeZoneChanged. */
    public static final String EXTRA_RESTART_REASON = "bz.zerotrust.extra.ALARM_RESTART_REASON";

    static final String CHANNEL = "bz.zerotrust.core/alarms";
    static final String ACTION_FIRE = "bz.zerotrust.core.action.ALARM_FIRE";
    /** Only on the tap of an alarm's notification; see {@link #takeOpened}. */
    static final String EXTRA_TAP = "bz.zerotrust.extra.ALARM_TAP";

    static final int MAX_ID = 200;
    static final int MAX_PAYLOAD = 4096;
    static final long MIN_TIMEOUT_MS = 1000L;
    /** Android gives a job ten minutes. */
    static final long MAX_TIMEOUT_MS = 9 * 60 * 1000L;
    /** A fire this much before the alarm's time means it was moved later. */
    private static final long EARLY_MS = 60 * 1000L;
    private static final int MAX_WAITING = 8;
    private static final int MAX_TAPS = 50;

    private static final String META = "bz.zerotrust.core.alarms_meta";
    private static final String TAPS = "bz.zerotrust.core.alarm_taps";
    private static final String KEY_ASKED = "askedExact";
    private static final String KEY_RESTART = "restartReceiver";
    private static final String KEY_RESTART_ACTION = "restartAction";
    private static final String KEY_RESTART_LOCKED = "restartBeforeUnlock";
    private static final Pattern CLASS_NAME =
            Pattern.compile("[A-Za-z_$][A-Za-z0-9_$]*(\\.[A-Za-z_$][A-Za-z0-9_$]*)+");
    private static final Pattern ENTRYPOINT = Pattern.compile("[A-Za-z_$][A-Za-z0-9_$]*");

    /** Disk and Keystore work stays off the main thread, in order. */
    static final ExecutorService IO = Executors.newSingleThreadExecutor();
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    /** Every Dart side running in this process, to tell of an alarm that fired. */
    private static final Set<ZtAlarms> LIVE = Collections.newSetFromMap(new ConcurrentHashMap<>());
    private static final AtomicBoolean RESTORED = new AtomicBoolean(false);

    private final Context context;
    private MethodChannel channel;
    /** Taps on alarm notifications that Dart hasn't taken yet. */
    private final List<Map<String, Object>> waiting = new ArrayList<>();

    ZtAlarms(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        channel = new MethodChannel(messenger, CHANNEL);
        channel.setMethodCallHandler(this);
        LIVE.add(this);
    }

    void dispose() {
        LIVE.remove(this);
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    // ---- The app's screen ------------------------------------------------

    /**
     * Once per process, when the app's screen opens: sets the app's alarms
     * again. Taking "Alarms & reminders" away stops the app and drops its
     * exact alarms with no broadcast (ZT Phone and Messages do the same on
     * open). Only in an app that has set alarms.
     */
    void restoreOnOpen() {
        if (RESTORED.getAndSet(true)) return;
        IO.execute(() -> {
            try {
                if (isEnabled(context, ZtAlarmRestartReceiver.class)) rearmAll(context);
            } catch (RuntimeException e) {
                // Tried again on the next restart or open.
            }
        });
    }

    /**
     * Keeps the tap on an alarm's notification from [intent] for Dart. The
     * intent carries only a random token; the id and payload come from this
     * phone's own record of the notification, so another app can't make one
     * up by opening this app.
     */
    void takeOpened(Intent intent) {
        if (intent == null) return;
        final String token;
        try {
            token = intent.getStringExtra(EXTRA_TAP);
        } catch (RuntimeException e) {
            return;
        }
        if (token == null) return;
        intent.removeExtra(EXTRA_TAP);
        if ((intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return;
        IO.execute(() -> {
            final Map<String, Object> tap = takeTap(context, token);
            if (tap == null) return;
            MAIN.post(() -> {
                waiting.add(tap);
                while (waiting.size() > MAX_WAITING) waiting.remove(0);
                if (channel != null) channel.invokeMethod("opened", null);
            });
        });
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "schedule": {
                final Map<String, Object> args = call.arguments();
                background(result, () -> {
                    final ZtAlarmStore.Entry entry = parse(context, args);
                    if (!ZtSealer.supported()) throw new Unsupported();
                    if (!ZtAlarmStore.put(context, entry)) {
                        throw new IllegalStateException("The alarm couldn't be kept: "
                                + "the store is full or the phone isn't unlocked yet.");
                    }
                    arm(context, entry);
                    updateReceivers(context);
                    return true;
                });
                return;
            }
            case "cancel": {
                final String id = call.argument("id");
                background(result, () -> cancel(context, id));
                return;
            }
            case "cancelAll":
                background(result, () -> cancelAll(context));
                return;
            case "list":
                background(result, () -> list(context));
                return;
            case "exactState": {
                final Map<String, Object> state = new HashMap<>();
                state.put("canBeExact", canBeExact(context));
                state.put("asked", meta(context).getBoolean(KEY_ASKED, false));
                state.put("sdk", Build.VERSION.SDK_INT);
                result.success(state);
                return;
            }
            case "markExactAsked":
                meta(context).edit().putBoolean(KEY_ASKED, true).apply();
                result.success(null);
                return;
            case "openExactSettings":
                result.success(openExactSettings(context));
                return;
            case "setRestartReceiver": {
                final String receiver = call.argument("receiver");
                final String action = call.argument("action");
                final Boolean beforeUnlock = call.argument("beforeUnlock");
                background(result, () -> {
                    setRestartReceiver(context, receiver, action, Boolean.TRUE.equals(beforeUnlock));
                    return null;
                });
                return;
            }
            case "takeOpened":
                result.success(new ArrayList<>(waiting));
                waiting.clear();
                return;
            default:
                result.notImplemented();
        }
    }

    // ---- Setting and cancelling -----------------------------------------

    /** Reads and checks Dart's arguments; the same checks as the Dart side. */
    static ZtAlarmStore.Entry parse(Context context, Map<String, Object> args) {
        if (args == null) throw new IllegalArgumentException("No alarm.");
        final ZtAlarmStore.Entry e = new ZtAlarmStore.Entry();
        e.id = checkId(args.get("id"));
        final Object at = args.get("at");
        if (!(at instanceof Number)) throw new IllegalArgumentException("at must be a time.");
        e.at = ((Number) at).longValue();
        final Object timing = args.get("timing");
        if (!"exact".equals(timing) && !"alarmClock".equals(timing) && !"inexact".equals(timing)) {
            throw new IllegalArgumentException("timing must be exact, alarmClock or inexact.");
        }
        e.timing = (String) timing;
        e.beforeUnlock = Boolean.TRUE.equals(args.get("beforeUnlock"));
        final Object payload = args.get("payload");
        e.payload = payload instanceof String ? (String) payload : "";
        if (e.payload.length() > MAX_PAYLOAD) {
            throw new IllegalArgumentException("payload is longer than " + MAX_PAYLOAD + ".");
        }
        final Object fire = args.get("fire");
        if (!(fire instanceof Map)) throw new IllegalArgumentException("fire is missing.");
        e.fire = new JSONObject((Map<?, ?>) fire);
        checkFire(context, e);
        return e;
    }

    static String checkId(Object id) {
        if (!(id instanceof String) || ((String) id).isEmpty() || ((String) id).length() > MAX_ID) {
            throw new IllegalArgumentException("id must be 1 to " + MAX_ID + " characters.");
        }
        return (String) id;
    }

    private static void checkFire(Context context, ZtAlarmStore.Entry e) {
        final JSONObject f = e.fire;
        switch (f.optString("type")) {
            case "notification": {
                if (f.optString("channelId").isEmpty() || f.optString("channelName").isEmpty()) {
                    throw new IllegalArgumentException("A notification needs its channel id and name.");
                }
                if (!(f.opt("id") instanceof Number)) {
                    throw new IllegalArgumentException("A notification needs its id.");
                }
                if (f.optString("title").isEmpty()) {
                    throw new IllegalArgumentException("A notification needs a title.");
                }
                final String activity = f.optString("activity");
                if (!activity.isEmpty()) checkComponent(context, activity, false);
                final JSONArray buttons = f.optJSONArray("buttons");
                if (buttons != null) {
                    if (buttons.length() > ZtNotify.MAX_BUTTONS) {
                        throw new IllegalArgumentException("At most " + ZtNotify.MAX_BUTTONS + " buttons.");
                    }
                    for (int i = 0; i < buttons.length(); i++) {
                        final JSONObject b = buttons.optJSONObject(i);
                        if (b == null || b.optString("label").isEmpty() || b.optString("action").isEmpty()) {
                            throw new IllegalArgumentException("A button needs a label and an action.");
                        }
                        checkComponent(context, b.optString("receiver"), true);
                    }
                }
                return;
            }
            case "broadcast":
                if (f.optString("action").isEmpty()) {
                    throw new IllegalArgumentException("A broadcast needs its action.");
                }
                checkComponent(context, f.optString("receiver"), true);
                return;
            case "dart": {
                if (!ENTRYPOINT.matcher(f.optString("entrypoint")).matches()) {
                    throw new IllegalArgumentException("entrypoint must be a Dart function name.");
                }
                final long timeout = f.optLong("timeoutMs", 0);
                if (timeout < MIN_TIMEOUT_MS || timeout > MAX_TIMEOUT_MS) {
                    throw new IllegalArgumentException("timeout must be 1 second to 9 minutes.");
                }
                if (e.beforeUnlock) {
                    throw new IllegalArgumentException("Dart can't run before the first unlock.");
                }
                return;
            }
            default:
                throw new IllegalArgumentException("fire must be notification, broadcast or dart.");
        }
    }

    /** The app's own receiver or activity, by its full class name. */
    @SuppressWarnings("deprecation")
    static void checkComponent(Context context, String className, boolean receiver) {
        if (className == null || !CLASS_NAME.matcher(className).matches()) {
            throw new IllegalArgumentException("Give the full class name of the app's own "
                    + (receiver ? "receiver." : "activity."));
        }
        final ComponentName name = new ComponentName(context.getPackageName(), className);
        try {
            if (receiver) {
                context.getPackageManager().getReceiverInfo(name, PackageManager.GET_DISABLED_COMPONENTS);
            } else {
                context.getPackageManager().getActivityInfo(name, PackageManager.GET_DISABLED_COMPONENTS);
            }
        } catch (PackageManager.NameNotFoundException ex) {
            throw new IllegalArgumentException(className + " isn't in this app's manifest.");
        }
    }

    static boolean cancel(Context context, String id) {
        if (id == null || id.isEmpty()) return false;
        final boolean had = ZtAlarmStore.contains(context, id);
        ZtAlarmStore.take(context, id);
        disarm(context, id);
        updateReceivers(context);
        return had;
    }

    static int cancelAll(Context context) {
        final List<String> ids = ZtAlarmStore.ids(context);
        for (String id : ids) {
            ZtAlarmStore.take(context, id);
            disarm(context, id);
        }
        updateReceivers(context);
        return ids.size();
    }

    static List<Map<String, Object>> list(Context context) {
        final List<ZtAlarmStore.Entry> entries = ZtAlarmStore.all(context);
        Collections.sort(entries, (a, b) -> Long.compare(a.at, b.at));
        final List<Map<String, Object>> out = new ArrayList<>();
        for (ZtAlarmStore.Entry e : entries) {
            final Map<String, Object> m = new HashMap<>();
            m.put("id", e.id);
            m.put("at", e.at);
            m.put("timing", e.timing);
            m.put("beforeUnlock", e.beforeUnlock);
            m.put("fire", e.fireType());
            m.put("payload", e.payload);
            out.add(m);
        }
        return out;
    }

    // ---- Android's alarms -----------------------------------------------

    /** Whether alarms can ring on the minute: Android 12+'s "Alarms & reminders". */
    static boolean canBeExact(Context context) {
        if (Build.VERSION.SDK_INT < 31) return true;
        final AlarmManager am = alarms(context);
        return am != null && am.canScheduleExactAlarms();
    }

    /** Android's "Alarms & reminders" page for the app. False when there is none. */
    static boolean openExactSettings(Context context) {
        meta(context).edit().putBoolean(KEY_ASKED, true).apply();
        if (Build.VERSION.SDK_INT < 31) return false;
        try {
            context.startActivity(new Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.parse("package:" + context.getPackageName()))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            return true;
        } catch (RuntimeException e) {
            return false;
        }
    }

    /**
     * Hands one alarm to Android. A time already past rings in a second
     * (late but not lost). Without "Alarms & reminders" an exact alarm
     * becomes one that is allowed while the phone dozes, a few minutes late
     * at most, as in ZT Phone, Messages and Clock.
     */
    static void arm(Context context, ZtAlarmStore.Entry e) {
        final AlarmManager am = alarms(context);
        if (am == null) return;
        final long when = Math.max(e.at, System.currentTimeMillis() + 1000);
        final PendingIntent fire = fireIntent(context, e.id);
        if ("alarmClock".equals(e.timing)) {
            try {
                // Exact, rings in Doze, may start a service from the
                // background, and shows as the next alarm.
                am.setAlarmClock(new AlarmManager.AlarmClockInfo(when, showIntent(context, e)), fire);
                return;
            } catch (SecurityException ex) {
                // No exact alarms allowed: the fallback below.
            }
        } else if ("exact".equals(e.timing) && canBeExact(context)) {
            try {
                if (Build.VERSION.SDK_INT >= 23) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, when, fire);
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, when, fire);
                }
                return;
            } catch (SecurityException ex) {
                // Taken away just now: the fallback below.
            }
        }
        if (Build.VERSION.SDK_INT >= 23) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, when, fire);
        } else {
            am.set(AlarmManager.RTC_WAKEUP, when, fire);
        }
    }

    static void disarm(Context context, String id) {
        final AlarmManager am = alarms(context);
        final PendingIntent fire = fireIntent(context, id);
        if (am != null) am.cancel(fire);
        fire.cancel();
    }

    /** Sets every alarm that can be read now again. */
    static void rearmAll(Context context) {
        for (ZtAlarmStore.Entry e : ZtAlarmStore.all(context)) arm(context, e);
    }

    private static PendingIntent fireIntent(Context context, String id) {
        final Intent intent = new Intent(ACTION_FIRE)
                .setComponent(new ComponentName(context, ZtAlarmReceiver.class))
                // Android compares the data, so each id's alarm is its own
                // whatever the request code.
                .setData(new Uri.Builder().scheme("ztcore").authority("alarm").appendPath(id).build())
                .putExtra(EXTRA_ID, id);
        return PendingIntent.getBroadcast(context, 0, intent, ZtNotify.immutable());
    }

    /** What the status bar's next alarm opens: the app. */
    private static PendingIntent showIntent(Context context, ZtAlarmStore.Entry e) {
        final String activity = e.fire.optString("activity");
        final Intent intent = activity.isEmpty()
                ? context.getPackageManager().getLaunchIntentForPackage(context.getPackageName())
                : new Intent().setComponent(new ComponentName(context.getPackageName(), activity));
        if (intent == null) return null;
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        return PendingIntent.getActivity(context, 0x5A54A1A2, intent, ZtNotify.immutable());
    }

    private static AlarmManager alarms(Context context) {
        return (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
    }

    // ---- Firing ---------------------------------------------------------

    /** Android's call at an alarm's time (off the main thread). */
    static void fire(Context context, String id) {
        if (id == null) return;
        final ZtAlarmStore.Entry e = ZtAlarmStore.get(context, id);
        if (e == null) {
            // Cancelled meanwhile; or kept with a key that is gone: dropped.
            if (ZtAlarmStore.credentialOpen(context)) ZtAlarmStore.take(context, id);
            return;
        }
        final long now = System.currentTimeMillis();
        if (e.at > now + EARLY_MS) {
            // Given a later time a moment ago: wait for that.
            arm(context, e);
            return;
        }
        // Taken out first, so it fires once however many ask at once.
        if (ZtAlarmStore.take(context, id) == null) return;
        try {
            deliver(context, e, now);
        } finally {
            tellDart(e, now);
            updateReceivers(context);
        }
    }

    private static void deliver(Context context, ZtAlarmStore.Entry e, long firedAt) {
        switch (e.fireType()) {
            case "notification": {
                final String token = newTap(context, e);
                ZtNotify.post(context, e.fire, e, token);
                return;
            }
            case "broadcast": {
                final Intent intent = new Intent(e.fire.optString("action"))
                        .setComponent(new ComponentName(context.getPackageName(), e.fire.optString("receiver")))
                        .addFlags(Intent.FLAG_RECEIVER_FOREGROUND);
                putExtras(intent, e, firedAt);
                context.sendBroadcast(intent);
                return;
            }
            case "dart":
                ZtJobs.runForAlarm(context, e, firedAt);
                return;
            default:
        }
    }

    static void putExtras(Intent intent, ZtAlarmStore.Entry e, long firedAt) {
        intent.putExtra(EXTRA_ID, e.id);
        intent.putExtra(EXTRA_PAYLOAD, e.payload == null ? "" : e.payload);
        intent.putExtra(EXTRA_AT, e.at);
        intent.putExtra(EXTRA_FIRED_AT, firedAt);
    }

    private static void tellDart(ZtAlarmStore.Entry e, long firedAt) {
        if (LIVE.isEmpty()) return;
        final Map<String, Object> event = new HashMap<>();
        event.put("id", e.id);
        event.put("payload", e.payload == null ? "" : e.payload);
        event.put("at", e.at);
        event.put("firedAt", firedAt);
        event.put("fire", e.fireType());
        MAIN.post(() -> {
            for (ZtAlarms a : LIVE) {
                if (a.channel != null) a.channel.invokeMethod("fired", event);
            }
        });
    }

    // ---- Taps on alarm notifications ------------------------------------

    /** A random token for the tap on [e]'s notification, kept with its id and payload. */
    private static String newTap(Context context, ZtAlarmStore.Entry e) {
        try {
            final byte[] bytes = new byte[16];
            new SecureRandom().nextBytes(bytes);
            final StringBuilder token = new StringBuilder();
            for (byte b : bytes) {
                token.append(Character.forDigit((b >> 4) & 0xf, 16));
                token.append(Character.forDigit(b & 0xf, 16));
            }
            final JSONObject o = new JSONObject();
            o.put("id", e.id);
            o.put("payload", e.payload == null ? "" : e.payload);
            o.put("t", System.currentTimeMillis());
            final SharedPreferences taps = tapHome(context, e.beforeUnlock);
            if (taps == null) return null;
            final SharedPreferences.Editor edit = taps.edit();
            final Map<String, ?> all = taps.getAll();
            if (all.size() >= MAX_TAPS) {
                // The oldest go: their notifications are long gone.
                final List<String> keys = new ArrayList<>(all.keySet());
                final Map<String, Long> times = new HashMap<>();
                for (String k : keys) times.put(k, tapTime((String) all.get(k)));
                Collections.sort(keys, (a, b) -> Long.compare(times.get(a), times.get(b)));
                for (int i = 0; i <= all.size() - MAX_TAPS; i++) edit.remove(keys.get(i));
            }
            edit.putString(token.toString(), ZtSealer.seal(o.toString())).commit();
            return token.toString();
        } catch (Exception ex) {
            return null;
        }
    }

    private static long tapTime(String sealed) {
        try {
            final String json = ZtSealer.open(sealed);
            return json == null ? 0L : new JSONObject(json).optLong("t");
        } catch (JSONException e) {
            return 0L;
        }
    }

    private static Map<String, Object> takeTap(Context context, String token) {
        // A tap on an alarm that rang before the first unlock was kept in
        // device-protected storage; any other in the usual storage.
        final Map<String, Object> tap = takeTapFrom(tapHome(context, false), token);
        return tap != null ? tap : takeTapFrom(tapHome(context, true), token);
    }

    private static Map<String, Object> takeTapFrom(SharedPreferences taps, String token) {
        if (taps == null) return null;
        try {
            final String sealed = taps.getString(token, null);
            if (sealed == null) return null;
            taps.edit().remove(token).commit();
            final String json = ZtSealer.open(sealed);
            if (json == null) return null;
            final JSONObject o = new JSONObject(json);
            final Map<String, Object> tap = new HashMap<>();
            tap.put("id", o.optString("id"));
            tap.put("payload", o.optString("payload"));
            return tap;
        } catch (JSONException | RuntimeException e) {
            return null;
        }
    }

    /**
     * Where taps are kept: device-protected storage (Android 7+) for alarms
     * that may ring before the first unlock, when the usual storage can't be
     * written; the usual storage otherwise. Null when that storage isn't open.
     */
    private static SharedPreferences tapHome(Context context, boolean beforeUnlock) {
        try {
            final Context app = context.getApplicationContext();
            if (beforeUnlock && Build.VERSION.SDK_INT >= 24) {
                final Context device = app.isDeviceProtectedStorage()
                        ? app : app.createDeviceProtectedStorageContext();
                return device.getSharedPreferences(TAPS, Context.MODE_PRIVATE);
            }
            if (!ZtAlarmStore.credentialOpen(context)) return null;
            return app.getSharedPreferences(TAPS, Context.MODE_PRIVATE);
        } catch (RuntimeException e) {
            return null;
        }
    }

    // ---- Restarts -------------------------------------------------------

    /** After a restart, an update, a time change, or "Alarms & reminders" given. */
    static void restarted(Context context, String action) {
        try {
            rearmAll(context);
        } finally {
            forwardRestart(context, reason(action));
        }
    }

    private static String reason(String action) {
        if (action == null) return "boot";
        switch (action) {
            case Intent.ACTION_LOCKED_BOOT_COMPLETED: return "lockedBoot";
            case Intent.ACTION_MY_PACKAGE_REPLACED: return "updated";
            case AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED: return "exactAllowed";
            case Intent.ACTION_TIME_CHANGED: return "timeChanged";
            case Intent.ACTION_TIMEZONE_CHANGED: return "timeZoneChanged";
            default: return "boot";
        }
    }

    /** Tells the app's own restart receiver, if it named one. */
    private static void forwardRestart(Context context, String reason) {
        final SharedPreferences meta = meta(context);
        final String receiver = meta.getString(KEY_RESTART, null);
        final String action = meta.getString(KEY_RESTART_ACTION, null);
        if (receiver == null || action == null) return;
        try {
            context.sendBroadcast(new Intent(action)
                    .setComponent(new ComponentName(context.getPackageName(), receiver))
                    .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
                    .putExtra(EXTRA_RESTART_REASON, reason));
        } catch (RuntimeException e) {
            // The receiver is gone in this version of the app.
        }
    }

    static void setRestartReceiver(Context context, String receiver, String action, boolean beforeUnlock) {
        final SharedPreferences.Editor edit = meta(context).edit();
        if (receiver == null) {
            edit.remove(KEY_RESTART).remove(KEY_RESTART_ACTION).remove(KEY_RESTART_LOCKED);
        } else {
            checkComponent(context, receiver, true);
            if (action == null || action.isEmpty()) {
                throw new IllegalArgumentException("The restart receiver needs its action.");
            }
            edit.putString(KEY_RESTART, receiver)
                    .putString(KEY_RESTART_ACTION, action)
                    .putBoolean(KEY_RESTART_LOCKED, beforeUnlock);
        }
        edit.commit();
        updateReceivers(context);
    }

    /**
     * The restart receivers are on only while the app keeps alarms or named
     * a restart receiver; the one for before the first unlock only while an
     * alarm (or the restart receiver) asks for that.
     */
    static void updateReceivers(Context context) {
        final SharedPreferences meta = meta(context);
        final boolean hook = meta.getString(KEY_RESTART, null) != null;
        final boolean lockedHook = hook && meta.getBoolean(KEY_RESTART_LOCKED, false);
        final boolean any = !ZtAlarmStore.isEmpty(context);
        if (any || hook) {
            setEnabled(context, ZtAlarmRestartReceiver.class, true);
        } else if (ZtAlarmStore.credentialOpen(context)) {
            // Before the first unlock the usual store can't be seen, so it
            // is only switched off once it can.
            setEnabled(context, ZtAlarmRestartReceiver.class, false);
        }
        setEnabled(context, ZtAlarmLockedBootReceiver.class,
                lockedHook || ZtAlarmStore.anyBeforeUnlock(context));
    }

    static boolean isEnabled(Context context, Class<?> component) {
        try {
            return context.getPackageManager().getComponentEnabledSetting(
                    new ComponentName(context, component))
                    == PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
        } catch (RuntimeException e) {
            return false;
        }
    }

    private static void setEnabled(Context context, Class<?> component, boolean on) {
        if (isEnabled(context, component) == on) return;
        try {
            context.getPackageManager().setComponentEnabledSetting(
                    new ComponentName(context, component),
                    // Off is the manifest's own state.
                    on ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                            : PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                    PackageManager.DONT_KILL_APP);
        } catch (RuntimeException e) {
            // A work profile that doesn't allow it: alarms still ring until a restart.
        }
    }

    /** Device-protected where there is one: read before the first unlock too. */
    static SharedPreferences meta(Context context) {
        Context app = context.getApplicationContext();
        if (Build.VERSION.SDK_INT >= 24 && !app.isDeviceProtectedStorage()) {
            app = app.createDeviceProtectedStorageContext();
        }
        return app.getSharedPreferences(META, Context.MODE_PRIVATE);
    }

    // ---- Threads --------------------------------------------------------

    interface Work {
        Object run() throws Exception;
    }

    static final class Unsupported extends RuntimeException {
        Unsupported() {
            super("Alarms need Android 6 or later.");
        }
    }

    /** Runs [work] on the IO thread and answers on the main thread. */
    static void background(MethodChannel.Result result, Work work) {
        IO.execute(() -> {
            try {
                final Object value = work.run();
                MAIN.post(() -> result.success(value));
            } catch (IllegalArgumentException e) {
                MAIN.post(() -> result.error("bad_args", e.getMessage(), null));
            } catch (Unsupported e) {
                MAIN.post(() -> result.error("unsupported", e.getMessage(), null));
            } catch (Exception e) {
                MAIN.post(() -> result.error("failed", String.valueOf(e.getMessage()), null));
            }
        });
    }
}
