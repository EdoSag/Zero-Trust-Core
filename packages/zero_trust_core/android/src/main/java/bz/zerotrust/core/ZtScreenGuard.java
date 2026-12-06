package bz.zerotrust.core;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.view.WindowManager;

import java.util.HashMap;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Keeps the app's screen out of screenshots, screen recordings, casts and
 * the recent-apps preview (FLAG_SECURE), unless the person allowed
 * screenshots in the app's settings.
 *
 * It is applied here, when the Flutter activity attaches, so it holds from
 * the first frame and an app needs no code for it. The app only says what
 * it wants before the person has chosen, in its manifest:
 *
 * <pre>
 * &lt;meta-data android:name="bz.zerotrust.core.SCREEN_GUARD"
 *            android:value="true" /&gt;
 * </pre>
 *
 * Without that line the guard is off until the person turns it on. The
 * choice is kept per app, on the device, in the app's own preferences.
 *
 * Attaching only ever adds the flag: an activity that set FLAG_SECURE
 * itself keeps it. The flag is cleared only when the person changes the
 * setting. An app that changes the flag at other moments (ZT Browser's
 * private tabs) asks {@link #isOn} before it clears it.
 */
public final class ZtScreenGuard implements MethodChannel.MethodCallHandler {
    static final String CHANNEL = "bz.zerotrust.core/screen_guard";
    static final String META_DEFAULT = "bz.zerotrust.core.SCREEN_GUARD";
    private static final String PREFS = "bz.zerotrust.core.screen_guard";
    private static final String KEY_ALLOW = "allow_screenshots";

    private final Context context;
    private MethodChannel channel;
    private Activity activity;

    ZtScreenGuard(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        channel = new MethodChannel(messenger, CHANNEL);
        channel.setMethodCallHandler(this);
    }

    void dispose() {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
        activity = null;
    }

    void onActivity(Activity attached) {
        activity = attached;
        if (attached != null && isOn(attached)) {
            attached.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        }
    }

    /** Is the screen guarded in this app now (the person's choice, or the
     * app's default while they haven't chosen)? */
    public static boolean isOn(Context context) {
        SharedPreferences prefs =
                context.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        if (prefs.contains(KEY_ALLOW)) return !prefs.getBoolean(KEY_ALLOW, false);
        return defaultOn(context);
    }

    /** What the app's manifest asks for before the person has chosen. */
    static boolean defaultOn(Context context) {
        try {
            ApplicationInfo info = context.getPackageManager().getApplicationInfo(
                    context.getPackageName(), PackageManager.GET_META_DATA);
            Bundle meta = info.metaData;
            return meta != null && meta.getBoolean(META_DEFAULT, false);
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "state": {
                Map<String, Object> state = new HashMap<>();
                state.put("on", isOn(context));
                state.put("default", defaultOn(context));
                result.success(state);
                break;
            }
            case "setAllowScreenshots": {
                Boolean allow = call.argument("allow");
                if (allow == null) {
                    result.error("bad_args", "allow is required", null);
                    break;
                }
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                        .edit().putBoolean(KEY_ALLOW, allow).apply();
                Activity current = activity;
                if (current != null) {
                    if (allow) {
                        current.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
                    } else {
                        current.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
                    }
                }
                result.success(!allow);
                break;
            }
            default:
                result.notImplemented();
        }
    }
}
