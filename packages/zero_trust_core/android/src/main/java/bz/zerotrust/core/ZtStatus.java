package bz.zerotrust.core;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;

import java.util.HashMap;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * The Dart side of {@link ZtStatusProvider}: keeps what this app publishes
 * about its protection, and reads another Zero-Trust app's.
 */
final class ZtStatus implements MethodChannel.MethodCallHandler {
    static final String CHANNEL = "bz.zerotrust.core/status";

    private final Context context;
    private MethodChannel channel;

    ZtStatus(Context context, BinaryMessenger messenger) {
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
            case "publish": {
                final Map<String, String> values = call.argument("values");
                final SharedPreferences.Editor editor = context
                        .getSharedPreferences(ZtStatusProvider.PREFS, Context.MODE_PRIVATE)
                        .edit()
                        .clear();
                if (values != null) {
                    for (Map.Entry<String, String> e : values.entrySet()) {
                        if (e.getKey() != null && e.getValue() != null) {
                            editor.putString(e.getKey(), e.getValue());
                        }
                    }
                }
                editor.apply();
                result.success(null);
                return;
            }
            case "read": {
                final String packageName = call.argument("package");
                result.success(packageName == null ? missing() : read(packageName));
                return;
            }
            default:
                result.notImplemented();
        }
    }

    private Map<String, Object> read(String packageName) {
        final PackageManager pm = context.getPackageManager();
        try {
            pm.getPackageInfo(packageName, 0);
        } catch (PackageManager.NameNotFoundException e) {
            return missing();
        }
        final Map<String, Object> answer = new HashMap<>();
        if (!ZtStatusProvider.sameSigner(context, packageName)) {
            answer.put("state", "other_signer");
            return answer;
        }
        final String authority = packageName + ZtStatusProvider.AUTHORITY_SUFFIX;
        if (pm.resolveContentProvider(authority, 0) == null) {
            answer.put("state", "no_hook");
            return answer;
        }
        final Map<String, String> values = new HashMap<>();
        try (Cursor cursor = context.getContentResolver().query(
                Uri.parse("content://" + authority + "/status"), null, null, null, null)) {
            if (cursor == null) {
                answer.put("state", "no_answer");
                return answer;
            }
            while (cursor.moveToNext()) {
                values.put(cursor.getString(0), cursor.getString(1));
            }
        } catch (RuntimeException e) {
            answer.put("state", "no_answer");
            return answer;
        }
        answer.put("state", "ok");
        answer.put("values", values);
        return answer;
    }

    private static Map<String, Object> missing() {
        final Map<String, Object> answer = new HashMap<>();
        answer.put("state", "missing");
        return answer;
    }
}
