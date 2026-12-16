package bz.zerotrust.core;

import android.app.job.JobParameters;
import android.app.job.JobService;
import android.os.PersistableBundle;

import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Runs a job of {@link ZtJobs} (or the Dart of an alarm) when Android says
 * so: the app's Dart entrypoint in an engine of its own
 * ({@link ZtBackgroundEngine}). Not exported; only JobScheduler binds it.
 */
public final class ZtJobService extends JobService {
    /** Job ids running in this process. */
    static final Set<Integer> RUNNING = Collections.newSetFromMap(new ConcurrentHashMap<>());

    private static final class Run {
        ZtBackgroundEngine engine;
        /** The app scheduled it again while it ran: Android let go of this run. */
        boolean detached;
    }

    /** Main thread only. */
    private final Map<Integer, Run> runs = new HashMap<>();

    @Override
    public boolean onStartJob(JobParameters params) {
        final int id = params.getJobId();
        final PersistableBundle x = params.getExtras();
        final String kind = x.getString(ZtJobs.X_KIND, "job");
        final String name = x.getString(ZtJobs.X_NAME, "");
        final String entrypoint = x.getString(ZtJobs.X_ENTRYPOINT);
        if (entrypoint == null || entrypoint.isEmpty()) return false;
        final long timeout = Math.max(ZtAlarms.MIN_TIMEOUT_MS,
                Math.min(ZtAlarms.MAX_TIMEOUT_MS, x.getLong(ZtJobs.X_TIMEOUT, ZtAlarms.MAX_TIMEOUT_MS)));
        final long now = System.currentTimeMillis();
        final Map<String, Object> args = new HashMap<>();
        args.put("kind", kind);
        args.put("name", name);
        args.put("payload", x.getString(ZtJobs.X_PAYLOAD, ""));
        args.put("at", x.getLong(ZtJobs.X_AT, now));
        args.put("firedAt", x.getLong(ZtJobs.X_FIRED_AT, now));
        final boolean alarm = "alarm".equals(kind);
        final Run run = new Run();
        ZtJobs.REPLACED.remove(id);
        try {
            run.engine = ZtBackgroundEngine.start(this, entrypoint, args, timeout, retry -> {
                if (runs.get(id) == run) runs.remove(id);
                if (!runs.containsKey(id)) RUNNING.remove(id);
                if (run.detached) return;
                // A finished alarm run frees its id; a job keeps its own.
                if (alarm && !retry) forgetLater(ZtJobs.ALARM_PREFIX + name);
                jobFinished(params, retry);
            });
        } catch (RuntimeException e) {
            if (alarm) forgetLater(ZtJobs.ALARM_PREFIX + name);
            return false;
        }
        runs.put(id, run);
        RUNNING.add(id);
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        final int id = params.getJobId();
        final Run run = runs.remove(id);
        RUNNING.remove(id);
        if (run == null) return false;
        if (ZtJobs.REPLACED.remove(id)) {
            // The app asked for this job again from inside this run (ZT
            // Mail's outbox asks for its next run as it ends): this run
            // finishes by itself; the new one is Android's.
            run.detached = true;
            return false;
        }
        // The condition went away, or Android's time is up: try again later.
        run.detached = true;
        if (run.engine != null) run.engine.stop();
        return true;
    }

    private void forgetLater(String name) {
        final android.content.Context app = getApplicationContext();
        ZtAlarms.IO.execute(() -> ZtJobs.forget(app, name));
    }
}
