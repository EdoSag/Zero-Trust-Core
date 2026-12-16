package bz.zerotrust.core;

import android.Manifest;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.PersistableBundle;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Background jobs by an app-chosen name: a Dart entrypoint that Android
 * runs once or about every so often, when its conditions hold (a
 * connection, battery not low), also while the app is closed or locked.
 * What ZT Mail (new-mail check, outbox) and ZT Privacy (daily check) each
 * built on WorkManager, here on Android's own JobScheduler, so the core
 * adds no library (and no start-up work) to every app.
 *
 * Job ids are taken from 0x5A540000 to 0x5A54FFFF, one per name, kept in
 * the app's preferences. WorkManager counts its ids up from 0, so an app
 * that still uses it while it moves doesn't meet them.
 */
final class ZtJobs implements MethodChannel.MethodCallHandler {
    static final String CHANNEL = "bz.zerotrust.core/jobs";
    static final int ID_BASE = 0x5A540000;
    static final int ID_SLOTS = 0x10000;
    /** The names of the runs of alarms that run Dart (see ZtAlarms). */
    static final String ALARM_PREFIX = "alarm:";
    static final int MAX_NAME = 100;
    static final long MIN_INTERVAL_MS = 15 * 60 * 1000L;
    static final long MIN_FLEX_MS = 5 * 60 * 1000L;
    static final long MIN_BACKOFF_MS = 10 * 1000L;
    static final long MAX_BACKOFF_MS = 5 * 60 * 60 * 1000L;

    static final String X_KIND = "kind";
    static final String X_NAME = "name";
    static final String X_ENTRYPOINT = "entrypoint";
    static final String X_TIMEOUT = "timeoutMs";
    static final String X_PAYLOAD = "payload";
    static final String X_AT = "at";
    static final String X_FIRED_AT = "firedAt";
    static final String X_PERIODIC = "periodic";
    static final String X_INTERVAL = "intervalMs";

    private static final String PREFS = "bz.zerotrust.core.jobs";
    private static final Pattern NAME = Pattern.compile("[A-Za-z0-9_.-]+");
    private static final Pattern ENTRYPOINT = Pattern.compile("[A-Za-z_$][A-Za-z0-9_$]*");
    private static final Object LOCK = new Object();

    /** Ids the app scheduled again while they ran here: that run ends by itself. */
    static final Set<Integer> REPLACED = Collections.newSetFromMap(new ConcurrentHashMap<>());

    private final Context context;
    private MethodChannel channel;

    ZtJobs(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        channel = new MethodChannel(messenger, CHANNEL);
        channel.setMethodCallHandler(this);
    }

    void dispose() {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "schedule": {
                final Map<String, Object> args = call.arguments();
                ZtAlarms.background(result, () -> schedule(context, args));
                return;
            }
            case "cancel": {
                final String name = call.argument("name");
                ZtAlarms.background(result, () -> cancel(context, name));
                return;
            }
            case "cancelAll":
                ZtAlarms.background(result, () -> cancelAll(context));
                return;
            case "list":
                ZtAlarms.background(result, () -> list(context));
                return;
            default:
                result.notImplemented();
        }
    }

    /** "scheduled", or "kept" when one was waiting and the app asked to keep it. */
    static String schedule(Context context, Map<String, Object> args) {
        if (args == null) throw new IllegalArgumentException("No job.");
        final String name = string(args, "name");
        if (!NAME.matcher(name).matches() || name.length() > MAX_NAME) {
            throw new IllegalArgumentException("name must be 1 to " + MAX_NAME
                    + " letters, digits, '_', '.' or '-'.");
        }
        final String entrypoint = string(args, "entrypoint");
        if (!ENTRYPOINT.matcher(entrypoint).matches()) {
            throw new IllegalArgumentException("entrypoint must be a Dart function name.");
        }
        final boolean periodic = Boolean.TRUE.equals(args.get("periodic"));
        final long interval = number(args, "intervalMs");
        final long flex = number(args, "flexMs");
        final long delay = number(args, "delayMs");
        final long backoff = number(args, "backoffMs");
        final long timeout = number(args, "timeoutMs");
        if (periodic && interval < MIN_INTERVAL_MS) {
            throw new IllegalArgumentException("A job repeats at most every 15 minutes.");
        }
        if (periodic && flex != 0 && (flex < MIN_FLEX_MS || flex > interval)) {
            throw new IllegalArgumentException("flex must be 5 minutes up to the interval.");
        }
        if (delay < 0 || (periodic && delay != 0)) {
            throw new IllegalArgumentException("delay must be 0 or more, and 0 for a repeating job.");
        }
        if (backoff < MIN_BACKOFF_MS || backoff > MAX_BACKOFF_MS) {
            throw new IllegalArgumentException("backoff must be 10 seconds to 5 hours.");
        }
        if (timeout < ZtAlarms.MIN_TIMEOUT_MS || timeout > ZtAlarms.MAX_TIMEOUT_MS) {
            throw new IllegalArgumentException("timeout must be 1 second to 9 minutes.");
        }
        final Object payloadArg = args.get("payload");
        final String payload = payloadArg instanceof String ? (String) payloadArg : "";
        if (payload.length() > ZtAlarms.MAX_PAYLOAD) {
            throw new IllegalArgumentException("payload is longer than " + ZtAlarms.MAX_PAYLOAD + ".");
        }
        final String network = string(args, "network");
        final String backoffPolicy = string(args, "backoff");

        final JobScheduler js = scheduler(context);
        if (js == null) throw new IllegalStateException("No JobScheduler.");
        synchronized (LOCK) {
            final int id = idFor(context, js, name);
            if ("keep".equals(args.get("existing")) && pending(js, id) != null) return "kept";

            final PersistableBundle extras = new PersistableBundle();
            extras.putString(X_KIND, "job");
            extras.putString(X_NAME, name);
            extras.putString(X_ENTRYPOINT, entrypoint);
            extras.putLong(X_TIMEOUT, timeout);
            extras.putString(X_PAYLOAD, payload);
            extras.putInt(X_PERIODIC, periodic ? 1 : 0);
            extras.putLong(X_INTERVAL, periodic ? interval : 0L);
            final JobInfo.Builder b = new JobInfo.Builder(id, new ComponentName(context, ZtJobService.class))
                    .setExtras(extras);
            boolean constrained = false;
            switch (network) {
                case "connected":
                    b.setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY);
                    constrained = true;
                    break;
                case "unmetered":
                    b.setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED);
                    constrained = true;
                    break;
                case "none":
                    break;
                default:
                    throw new IllegalArgumentException("network must be none, connected or unmetered.");
            }
            if (Boolean.TRUE.equals(args.get("charging"))) {
                b.setRequiresCharging(true);
                constrained = true;
            }
            if (Boolean.TRUE.equals(args.get("idle"))) {
                b.setRequiresDeviceIdle(true);
                constrained = true;
            }
            if (Boolean.TRUE.equals(args.get("batteryNotLow")) && Build.VERSION.SDK_INT >= 26) {
                b.setRequiresBatteryNotLow(true);
                constrained = true;
            }
            if (periodic) {
                if (Build.VERSION.SDK_INT >= 24 && flex != 0) {
                    b.setPeriodic(interval, flex);
                } else {
                    b.setPeriodic(interval);
                }
            } else if (delay > 0) {
                b.setMinimumLatency(delay);
            } else if (!constrained) {
                // A job with no condition at all must say when it is due: now.
                b.setOverrideDeadline(0);
            }
            // Android refuses a back-off on a job that waits for the phone to be idle.
            if (!Boolean.TRUE.equals(args.get("idle"))) {
                b.setBackoffCriteria(backoff, "exponential".equals(backoffPolicy)
                        ? JobInfo.BACKOFF_POLICY_EXPONENTIAL : JobInfo.BACKOFF_POLICY_LINEAR);
            }
            // Kept over a restart only when the app may hear of restarts.
            if (mayPersist(context)) b.setPersisted(true);
            if (isRunning(id)) REPLACED.add(id);
            if (js.schedule(b.build()) != JobScheduler.RESULT_SUCCESS) {
                REPLACED.remove(id);
                throw new IllegalStateException("Android didn't take the job.");
            }
            return "scheduled";
        }
    }

    /**
     * Runs the alarm [e]'s Dart entrypoint now, as a job: an alarm's
     * receiver may only run for seconds. Expedited where Android has that
     * (12+), so it also runs while the phone dozes.
     */
    static void runForAlarm(Context context, ZtAlarmStore.Entry e, long firedAt) {
        final JobScheduler js = scheduler(context);
        if (js == null) return;
        final PersistableBundle extras = new PersistableBundle();
        extras.putString(X_KIND, "alarm");
        extras.putString(X_NAME, e.id);
        extras.putString(X_ENTRYPOINT, e.fire.optString("entrypoint"));
        extras.putLong(X_TIMEOUT, e.fire.optLong("timeoutMs", ZtAlarms.MAX_TIMEOUT_MS));
        extras.putString(X_PAYLOAD, e.payload == null ? "" : e.payload);
        extras.putLong(X_AT, e.at);
        extras.putLong(X_FIRED_AT, firedAt);
        extras.putInt(X_PERIODIC, 0);
        synchronized (LOCK) {
            final int id = idFor(context, js, ALARM_PREFIX + e.id);
            final JobInfo.Builder b = new JobInfo.Builder(id, new ComponentName(context, ZtJobService.class))
                    .setExtras(extras);
            if (Build.VERSION.SDK_INT >= 31) {
                b.setExpedited(true);
            } else {
                b.setOverrideDeadline(0);
            }
            if (isRunning(id)) REPLACED.add(id);
            int result;
            try {
                result = js.schedule(b.build());
            } catch (RuntimeException ex) {
                result = JobScheduler.RESULT_FAILURE;
            }
            if (result != JobScheduler.RESULT_SUCCESS && Build.VERSION.SDK_INT >= 31) {
                // Out of expedited time (a failure result or an exception):
                // as a plain job, due now, so the alarm's run isn't lost.
                try {
                    result = js.schedule(new JobInfo.Builder(id, new ComponentName(context, ZtJobService.class))
                            .setExtras(extras).setOverrideDeadline(0).build());
                } catch (RuntimeException ignored) {
                    result = JobScheduler.RESULT_FAILURE;
                }
            }
            if (result != JobScheduler.RESULT_SUCCESS) REPLACED.remove(id);
        }
    }

    static boolean cancel(Context context, String name) {
        if (name == null || name.isEmpty()) return false;
        final JobScheduler js = scheduler(context);
        synchronized (LOCK) {
            final SharedPreferences prefs = prefs(context);
            if (!prefs.contains(name)) return false;
            final int id = prefs.getInt(name, 0);
            final boolean had = js != null && pending(js, id) != null;
            if (js != null) js.cancel(id);
            prefs.edit().remove(name).commit();
            return had;
        }
    }

    /** Every job the app scheduled (not the runs of alarms). */
    static int cancelAll(Context context) {
        int n = 0;
        synchronized (LOCK) {
            for (String name : new ArrayList<>(prefs(context).getAll().keySet())) {
                if (name.startsWith(ALARM_PREFIX)) continue;
                if (cancel(context, name)) n++;
            }
        }
        return n;
    }

    static List<Map<String, Object>> list(Context context) {
        final List<Map<String, Object>> out = new ArrayList<>();
        final JobScheduler js = scheduler(context);
        if (js == null) return out;
        for (JobInfo info : js.getAllPendingJobs()) {
            if (!isOurs(context, info)) continue;
            final PersistableBundle x = info.getExtras();
            if (!"job".equals(x.getString(X_KIND))) continue;
            final Map<String, Object> m = new HashMap<>();
            m.put("name", x.getString(X_NAME));
            m.put("entrypoint", x.getString(X_ENTRYPOINT));
            m.put("periodic", x.getInt(X_PERIODIC) == 1);
            m.put("intervalMs", x.getLong(X_INTERVAL));
            m.put("survivesRestart", info.isPersisted());
            out.add(m);
        }
        return out;
    }

    /** A one-off run is over: its id is free again. */
    static void forget(Context context, String name) {
        synchronized (LOCK) {
            prefs(context).edit().remove(name).commit();
        }
    }

    // ---- Ids ------------------------------------------------------------

    /** The job id of [name]: kept, or a free one in the core's range. */
    private static int idFor(Context context, JobScheduler js, String name) {
        final SharedPreferences prefs = prefs(context);
        if (prefs.contains(name)) return prefs.getInt(name, 0);
        final Set<Integer> used = new HashSet<>();
        for (Object v : prefs.getAll().values()) {
            if (v instanceof Integer) used.add((Integer) v);
        }
        // Another scheduler of the app (WorkManager) may use one too.
        for (JobInfo info : js.getAllPendingJobs()) {
            if (!isOurs(context, info)) used.add(info.getId());
        }
        int slot = name.hashCode() & (ID_SLOTS - 1);
        for (int i = 0; i < ID_SLOTS; i++) {
            final int id = ID_BASE + ((slot + i) & (ID_SLOTS - 1));
            if (!used.contains(id)) {
                prefs.edit().putInt(name, id).commit();
                return id;
            }
        }
        throw new IllegalStateException("No job id left.");
    }

    private static JobInfo pending(JobScheduler js, int id) {
        if (Build.VERSION.SDK_INT >= 24) return js.getPendingJob(id);
        for (JobInfo info : js.getAllPendingJobs()) {
            if (info.getId() == id) return info;
        }
        return null;
    }

    private static boolean isOurs(Context context, JobInfo info) {
        final ComponentName service = info.getService();
        return service != null
                && context.getPackageName().equals(service.getPackageName())
                && ZtJobService.class.getName().equals(service.getClassName());
    }

    private static boolean isRunning(int id) {
        return ZtJobService.RUNNING.contains(id);
    }

    private static boolean mayPersist(Context context) {
        return context.checkCallingOrSelfPermission(Manifest.permission.RECEIVE_BOOT_COMPLETED)
                == PackageManager.PERMISSION_GRANTED;
    }

    private static JobScheduler scheduler(Context context) {
        return (JobScheduler) context.getSystemService(Context.JOB_SCHEDULER_SERVICE);
    }

    private static SharedPreferences prefs(Context context) {
        return context.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    private static String string(Map<String, Object> args, String key) {
        final Object v = args.get(key);
        return v instanceof String ? (String) v : "";
    }

    private static long number(Map<String, Object> args, String key) {
        final Object v = args.get(key);
        return v instanceof Number ? ((Number) v).longValue() : 0L;
    }
}
