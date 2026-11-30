package dev.sagron.zt_actions;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Bundle;

import androidx.annotation.NonNull;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

/**
 * Carries an action from ZT Assist to the app that owns the data, and the
 * app's answer back. See lib/zt_actions.dart.
 *
 * <p>An action is an activity result, like the Insert protocol of
 * ZT Keyboard: ZT Assist starts the app's main screen with
 * bz.zerotrust.action.RUN and waits for the result. Nothing else is
 * exported, and no permission is needed, because every Zero-Trust app is
 * signed with the same key:
 *
 * <ul>
 *   <li>the app takes a call only from dev.sagron.zerotrustassist, and only
 *       when it is signed with the app's own key. The caller is known only
 *       when the screen is created with a result expected, so the check is
 *       made when the plugin first meets the screen (its onCreate), never on
 *       a later intent;
 *   <li>ZT Assist hands a call only to an app signed with its own key.
 * </ul>
 *
 * <p>The extra names below are a contract with every app; change them
 * everywhere.
 */
public class ZtActionsPlugin implements FlutterPlugin, ActivityAware,
        MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
    static final String ACTION_RUN = "bz.zerotrust.action.RUN";
    static final String EXTRA_CALL = "bz.zerotrust.extra.ACTION_CALL";
    static final String EXTRA_RESULT = "bz.zerotrust.extra.ACTION_RESULT";
    /** Activity meta-data: the action ids an app takes, comma-separated. */
    static final String META_ACTIONS = "bz.zerotrust.actions";
    /** Activity meta-data: the newest contract version an app speaks. */
    static final String META_PROTOCOL = "bz.zerotrust.actions.protocol";
    static final String ASSIST_PACKAGE = "dev.sagron.zerotrustassist";
    static final String SUITE_PREFIX = "dev.sagron.zerotrust";
    /** Same as ZtActionContract.maxMessageLength. */
    static final int MAX_MESSAGE = 50000;
    static final int REQUEST_RUN = 0x5a54; // "ZT"

    private Context context;
    private MethodChannel channel;
    private ActivityPluginBinding binding;

    /** The checked call this screen was opened with, until answered. */
    private String incoming;
    /** The screen the call belongs to; a later screen never inherits it. */
    private Activity incomingFor;
    /** ZT Assist side: the hand-over waiting for its answer. */
    private MethodChannel.Result waiting;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding flutter) {
        context = flutter.getApplicationContext();
        channel = new MethodChannel(flutter.getBinaryMessenger(), "dev.sagron.zt_actions");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding flutter) {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
        context = null;
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding activity) {
        attach(activity);
        take(activity.getActivity());
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding activity) {
        // The same screen, turned: the call it was opened with still holds.
        if (incomingFor != null) incomingFor = activity.getActivity();
        attach(activity);
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        detach();
    }

    @Override
    public void onDetachedFromActivity() {
        detach();
        incoming = null;
        incomingFor = null;
        // The screen is gone; its hand-over will never be answered here.
        finishWaiting(null);
    }

    private void attach(ActivityPluginBinding activity) {
        binding = activity;
        binding.addActivityResultListener(this);
    }

    private void detach() {
        if (binding != null) binding.removeActivityResultListener(this);
        binding = null;
    }

    /** Checks a call the screen was opened with. */
    private void take(Activity activity) {
        final Intent intent = activity.getIntent();
        if (intent == null || !ACTION_RUN.equals(intent.getAction())) return;
        final String call = intent.getStringExtra(EXTRA_CALL);
        // Set only for a screen started for a result, and not spoofable.
        final String caller = activity.getCallingPackage();
        if (ASSIST_PACKAGE.equals(caller) && sameSigner(caller)
                && call != null && call.length() <= MAX_MESSAGE) {
            incoming = call;
            incomingFor = activity;
            return;
        }
        // Someone else dressed up as ZT Assist: close before the app shows
        // anything.
        activity.setResult(Activity.RESULT_CANCELED);
        activity.finish();
    }

    private boolean sameSigner(String other) {
        return context.getPackageManager().checkSignatures(context.getPackageName(), other)
                == PackageManager.SIGNATURE_MATCH;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "incoming":
                final Activity current = binding == null ? null : binding.getActivity();
                result.success(current != null && current == incomingFor ? incoming : null);
                break;
            case "answer":
                answer(call.arguments(), result);
                break;
            case "apps":
                result.success(apps());
                break;
            case "run":
                run(call.argument("package"), call.argument("call"), result);
                break;
            default:
                result.notImplemented();
        }
    }

    private void answer(String answer, MethodChannel.Result result) {
        final Activity activity = binding == null ? null : binding.getActivity();
        if (activity == null || activity != incomingFor || answer == null) {
            result.error("no_call", "This screen was not opened by ZT Assist", null);
            return;
        }
        incoming = null;
        incomingFor = null;
        final Intent data = new Intent();
        if (answer.length() <= MAX_MESSAGE) data.putExtra(EXTRA_RESULT, answer);
        activity.setResult(Activity.RESULT_OK, data);
        activity.finish();
        result.success(null);
    }

    @SuppressWarnings("deprecation") // The flag-int overload covers Android 5 to 16.
    private List<Map<String, Object>> apps() {
        final PackageManager packages = context.getPackageManager();
        final List<ResolveInfo> found = packages.queryIntentActivities(
                new Intent(ACTION_RUN), PackageManager.GET_META_DATA);
        final List<Map<String, Object>> apps = new ArrayList<>();
        final Set<String> seen = new HashSet<>();
        for (ResolveInfo info : found) {
            final ActivityInfo activity = info.activityInfo;
            if (activity == null) continue;
            final String name = activity.packageName;
            if (!name.startsWith(SUITE_PREFIX) || !seen.add(name) || !sameSigner(name)) continue;
            final Bundle meta = activity.metaData;
            final Map<String, Object> app = new HashMap<>();
            app.put("package", name);
            app.put("actions", meta == null ? "" : meta.getString(META_ACTIONS, ""));
            app.put("protocol", meta == null ? 1 : meta.getInt(META_PROTOCOL, 1));
            apps.add(app);
        }
        return apps;
    }

    private void run(String target, String call, MethodChannel.Result result) {
        final Activity activity = binding == null ? null : binding.getActivity();
        if (activity == null) {
            result.error("no_screen", "No screen to start from", null);
            return;
        }
        if (waiting != null) {
            result.error("busy", "Another app is still open", null);
            return;
        }
        if (target == null || !target.startsWith(SUITE_PREFIX) || call == null
                || call.length() > MAX_MESSAGE) {
            result.error("bad_call", "Not a Zero-Trust app or not a call", null);
            return;
        }
        try {
            context.getPackageManager().getPackageInfo(target, 0);
        } catch (PackageManager.NameNotFoundException missing) {
            result.error("not_installed", target, null);
            return;
        }
        if (!sameSigner(target)) {
            // Something else holds a Zero-Trust app's name: it gets nothing.
            result.error("untrusted", target, null);
            return;
        }
        final Intent intent = new Intent(ACTION_RUN)
                .setPackage(target)
                .putExtra(EXTRA_CALL, call);
        waiting = result;
        try {
            activity.startActivityForResult(intent, REQUEST_RUN);
        } catch (ActivityNotFoundException | SecurityException error) {
            waiting = null;
            result.error("not_taken", error.getMessage(), null);
        }
    }

    @Override
    public boolean onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_RUN) return false;
        finishWaiting(resultCode == Activity.RESULT_OK && data != null
                ? data.getStringExtra(EXTRA_RESULT) : null);
        return true;
    }

    /** Null answers count as cancelled on the Dart side. */
    private void finishWaiting(String answer) {
        final MethodChannel.Result result = waiting;
        waiting = null;
        if (result != null) result.success(answer);
    }
}
