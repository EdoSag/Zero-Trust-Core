package bz.zerotrust.core;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import org.json.JSONObject;

import java.util.HashMap;
import java.util.Map;

import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Runs one Dart entrypoint of the app (a top-level function in
 * lib/main.dart marked {@code @pragma('vm:entry-point')}) in a Flutter
 * engine of its own, with no screen: for a background job
 * ({@link ZtJobService}) and for an alarm that runs Dart. The same as the
 * DartJobWorker of ZT Mail and the DailyCheckWorker of ZT Privacy.
 *
 * Dart talks back on {@code bz.zerotrust.core/background} (ZtBackground on
 * the Dart side): what this run is, a notification to post, and "finish",
 * which ends the run. A run that never finishes is ended after its
 * timeout.
 *
 * The app's plugins are in the engine as usual. An app whose background
 * code needs its own Android channels sets them up in {@link #setSetup},
 * from its Application's onCreate (the background starts without an
 * activity).
 */
public final class ZtBackgroundEngine {
    /** Gives the app's own channels to a background engine. */
    public interface Setup {
        /** Called on the main thread before [entrypoint] runs in [engine]. */
        void onEngine(Context context, FlutterEngine engine, String entrypoint);
    }

    interface Done {
        /** On the main thread, once. [retry] when Dart asked to be run again later. */
        void finished(boolean retry);
    }

    static final String CHANNEL = "bz.zerotrust.core/background";
    private static volatile Setup setup;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Context context;
    private final Done done;
    private FlutterEngine engine;
    private boolean ended;
    private final Runnable timeout = () -> end(false);

    /** Sets (or with null, clears) the app's background channels. */
    public static void setSetup(Setup s) {
        setup = s;
    }

    private ZtBackgroundEngine(Context context, Done done) {
        this.context = context.getApplicationContext();
        this.done = done;
    }

    /**
     * Starts [entrypoint] with [args] for Dart's ZtBackground. On the main
     * thread. Throws when the engine can't start.
     */
    static ZtBackgroundEngine start(Context context, String entrypoint, Map<String, Object> args,
            long timeoutMs, Done done) {
        final ZtBackgroundEngine run = new ZtBackgroundEngine(context, done);
        try {
            run.launch(entrypoint, args, timeoutMs);
        } catch (RuntimeException e) {
            run.stop();
            throw e;
        }
        return run;
    }

    private void launch(String entrypoint, Map<String, Object> args, long timeoutMs) {
        final FlutterLoader loader = FlutterInjector.instance().flutterLoader();
        loader.startInitialization(context);
        loader.ensureInitializationComplete(context, null);
        engine = new FlutterEngine(context);
        final Map<String, Object> runArgs = new HashMap<>(args);
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler((MethodCall call, MethodChannel.Result result) -> {
                    switch (call.method) {
                        case "run":
                            result.success(runArgs);
                            return;
                        case "notify": {
                            final Map<String, Object> spec = call.arguments();
                            result.success(spec != null && ZtNotify.post(context, new JSONObject(spec)));
                            return;
                        }
                        case "notificationsAllowed":
                            result.success(ZtNotify.allowed(context));
                            return;
                        case "finish": {
                            final Boolean retry = call.argument("retry");
                            result.success(null);
                            end(Boolean.TRUE.equals(retry));
                            return;
                        }
                        default:
                            result.notImplemented();
                    }
                });
        final Setup s = setup;
        if (s != null) {
            try {
                s.onEngine(context, engine, entrypoint);
            } catch (RuntimeException e) {
                // The app's channels are missing; its Dart code can tell.
            }
        }
        main.postDelayed(timeout, timeoutMs);
        engine.getDartExecutor().executeDartEntrypoint(
                new DartExecutor.DartEntrypoint(loader.findAppBundlePath(), entrypoint));
    }

    /** Ends the run: Dart finished, or the time ran out. */
    private void end(boolean retry) {
        if (ended) return;
        ended = true;
        main.removeCallbacks(timeout);
        // After the answer to "finish" has gone back to Dart.
        main.post(this::destroy);
        done.finished(retry);
    }

    /** Stops the run without telling [done] (Android stopped the job). */
    void stop() {
        if (ended) return;
        ended = true;
        main.removeCallbacks(timeout);
        destroy();
    }

    private void destroy() {
        if (engine == null) return;
        try {
            engine.destroy();
        } catch (RuntimeException e) {
            // Already gone.
        }
        engine = null;
    }
}
