package bz.zerotrust.core;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * The alarms an app set, so they can be set again after a restart or an
 * update (Android forgets them) and so an alarm knows what to do when it
 * fires while the app is closed or locked.
 *
 * Each alarm is one entry, keyed by the app's id, sealed with a Keystore
 * key ({@link ZtSealer}). Alarms that must ring before the phone's first
 * unlock live in device-protected storage; the rest in the usual
 * (credential-protected) storage.
 */
final class ZtAlarmStore {
    static final String PREFS = "bz.zerotrust.core.alarms";
    /** Android keeps at most 500 alarms per app. */
    static final int MAX_ALARMS = 500;
    private static final Object LOCK = new Object();

    private ZtAlarmStore() {}

    static final class Entry {
        String id;
        long at;
        /** exact, alarmClock or inexact. */
        String timing;
        boolean beforeUnlock;
        /** What happens when it fires; see ZtAlarms. */
        JSONObject fire;
        String payload;

        String fireType() {
            return fire == null ? "" : fire.optString("type");
        }

        String toJson() throws JSONException {
            final JSONObject o = new JSONObject();
            o.put("at", at);
            o.put("timing", timing);
            o.put("beforeUnlock", beforeUnlock);
            o.put("fire", fire);
            o.put("payload", payload == null ? "" : payload);
            return o.toString();
        }

        static Entry fromJson(String id, String json) {
            try {
                final JSONObject o = new JSONObject(json);
                final Entry e = new Entry();
                e.id = id;
                e.at = o.getLong("at");
                e.timing = o.optString("timing", "exact");
                e.beforeUnlock = o.optBoolean("beforeUnlock");
                e.fire = o.optJSONObject("fire");
                e.payload = o.optString("payload");
                return e.fire == null ? null : e;
            } catch (JSONException e) {
                return null;
            }
        }
    }

    /** Credential-protected storage. Null before the first unlock. */
    private static SharedPreferences ce(Context context) {
        try {
            final Context app = context.getApplicationContext();
            final SharedPreferences prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            // Reading is what fails while the phone is still locked.
            prefs.getAll();
            return prefs;
        } catch (RuntimeException e) {
            return null;
        }
    }

    /** Device-protected storage (Android 7+), readable before the first unlock. */
    private static SharedPreferences de(Context context) {
        if (Build.VERSION.SDK_INT < 24) return null;
        try {
            final Context app = context.getApplicationContext();
            final Context device = app.isDeviceProtectedStorage()
                    ? app : app.createDeviceProtectedStorageContext();
            return device.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        } catch (RuntimeException e) {
            return null;
        }
    }

    /** Where an entry belongs; null when that storage isn't open. */
    private static SharedPreferences home(Context context, boolean beforeUnlock) {
        if (beforeUnlock) {
            final SharedPreferences device = de(context);
            if (device != null) return device;
        }
        return ce(context);
    }

    private static Entry read(SharedPreferences prefs, String id) {
        if (prefs == null) return null;
        final String json = ZtSealer.open(prefs.getString(id, null));
        return json == null ? null : Entry.fromJson(id, json);
    }

    static Entry get(Context context, String id) {
        synchronized (LOCK) {
            final Entry device = read(de(context), id);
            return device != null ? device : read(ce(context), id);
        }
    }

    /**
     * Keeps [entry], replacing one with the same id. False when its storage
     * isn't open (before the first unlock) or the store is full.
     */
    static boolean put(Context context, Entry entry) throws Exception {
        synchronized (LOCK) {
            final SharedPreferences home = home(context, entry.beforeUnlock);
            if (home == null) return false;
            final boolean known = has(de(context), entry.id) || has(ce(context), entry.id);
            if (!known && count(context) >= MAX_ALARMS) return false;
            final String sealed = ZtSealer.seal(entry.toJson());
            // Only in one place: moving between the two storages removes the old.
            for (SharedPreferences prefs : new SharedPreferences[] {de(context), ce(context)}) {
                if (prefs != null && prefs != home && prefs.contains(entry.id)) {
                    prefs.edit().remove(entry.id).commit();
                }
            }
            return home.edit().putString(entry.id, sealed).commit();
        }
    }

    /** Removes the entry and returns it (null when there was none). */
    static Entry take(Context context, String id) {
        synchronized (LOCK) {
            Entry found = null;
            for (SharedPreferences prefs : new SharedPreferences[] {de(context), ce(context)}) {
                if (prefs == null || !prefs.contains(id)) continue;
                final Entry e = read(prefs, id);
                if (found == null) found = e;
                prefs.edit().remove(id).commit();
            }
            return found;
        }
    }

    /**
     * Whether an entry with [id] is kept (readable or not). Used to remove
     * one whose key is gone, too.
     */
    static boolean contains(Context context, String id) {
        synchronized (LOCK) {
            return has(de(context), id) || has(ce(context), id);
        }
    }

    /** Every alarm that can be read now. Before the first unlock: only the ones set to ring then. */
    static List<Entry> all(Context context) {
        synchronized (LOCK) {
            final List<Entry> out = new ArrayList<>();
            for (SharedPreferences prefs : new SharedPreferences[] {de(context), ce(context)}) {
                if (prefs == null) continue;
                for (Map.Entry<String, ?> kv : prefs.getAll().entrySet()) {
                    if (!(kv.getValue() instanceof String)) continue;
                    final String json = ZtSealer.open((String) kv.getValue());
                    final Entry e = json == null ? null : Entry.fromJson(kv.getKey(), json);
                    if (e != null) out.add(e);
                }
            }
            return out;
        }
    }

    /** Every id kept, readable or not. */
    static List<String> ids(Context context) {
        synchronized (LOCK) {
            final List<String> out = new ArrayList<>();
            for (SharedPreferences prefs : new SharedPreferences[] {de(context), ce(context)}) {
                if (prefs == null) continue;
                for (String id : prefs.getAll().keySet()) {
                    if (!out.contains(id)) out.add(id);
                }
            }
            return out;
        }
    }

    /** Whether nothing is kept. Before the first unlock, only what can be seen. */
    static boolean isEmpty(Context context) {
        synchronized (LOCK) {
            final SharedPreferences device = de(context);
            final SharedPreferences cred = ce(context);
            return (device == null || device.getAll().isEmpty())
                    && (cred == null || cred.getAll().isEmpty());
        }
    }

    /** Whether the usual storage can be read (false before the first unlock). */
    static boolean credentialOpen(Context context) {
        return ce(context) != null;
    }

    /** Whether any alarm is set to ring before the first unlock. */
    static boolean anyBeforeUnlock(Context context) {
        synchronized (LOCK) {
            final SharedPreferences device = de(context);
            return device != null && !device.getAll().isEmpty();
        }
    }

    private static boolean has(SharedPreferences prefs, String id) {
        return prefs != null && prefs.contains(id);
    }

    private static int count(Context context) {
        int n = 0;
        for (SharedPreferences prefs : new SharedPreferences[] {de(context), ce(context)}) {
            if (prefs != null) n += prefs.getAll().size();
        }
        return n;
    }
}
