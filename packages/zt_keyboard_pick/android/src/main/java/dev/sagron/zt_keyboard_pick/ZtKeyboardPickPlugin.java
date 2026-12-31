package dev.sagron.zt_keyboard_pick;

import android.app.Activity;

import androidx.annotation.NonNull;

import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * The Dart side's way to the pick {@link ZtKeyboardPick} checked when the
 * screen was created: {@code request} reads it, {@code answer} answers it
 * and closes the screen. See lib/zt_keyboard_pick.dart.
 *
 * <p>Nothing is checked here: a screen whose activity did not call
 * {@link ZtKeyboardPick#onCreate} has no request, and its answers go
 * nowhere.
 */
public class ZtKeyboardPickPlugin implements FlutterPlugin, ActivityAware,
        MethodChannel.MethodCallHandler {
    static final String CHANNEL = "dev.sagron.zt_keyboard_pick";

    private MethodChannel channel;
    private ActivityPluginBinding binding;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding flutter) {
        channel = new MethodChannel(flutter.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding flutter) {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding activity) {
        binding = activity;
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding activity) {
        binding = activity;
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        binding = null;
    }

    @Override
    public void onDetachedFromActivity() {
        binding = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        final Activity activity = binding == null ? null : binding.getActivity();
        switch (call.method) {
            case "request":
                result.success(ZtKeyboardPick.request(activity));
                break;
            case "answer": {
                final Object arguments = call.arguments;
                final Map<?, ?> answer = arguments instanceof Map ? (Map<?, ?>) arguments : null;
                final Object text = answer == null ? null : answer.get("text");
                @SuppressWarnings("unchecked")
                final Map<String, ?> details = (Map<String, ?>) answer;
                result.success(ZtKeyboardPick.answer(
                        activity, text instanceof String ? (String) text : null, details));
                break;
            }
            default:
                result.notImplemented();
        }
    }
}
