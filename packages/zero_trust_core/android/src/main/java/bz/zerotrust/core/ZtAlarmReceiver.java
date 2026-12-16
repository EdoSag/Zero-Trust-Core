package bz.zerotrust.core;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * An alarm the app set with {@link ZtAlarms} is due. Not exported: only
 * the core's own PendingIntent reaches it.
 */
public final class ZtAlarmReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !ZtAlarms.ACTION_FIRE.equals(intent.getAction())) return;
        final String id = intent.getStringExtra(ZtAlarms.EXTRA_ID);
        if (id == null) return;
        final Context app = context.getApplicationContext();
        final PendingResult pending = goAsync();
        // The Keystore and the store's disk stay off the main thread.
        ZtAlarms.IO.execute(() -> {
            try {
                ZtAlarms.fire(app, id);
            } catch (RuntimeException e) {
                // Nothing more to do for this alarm.
            } finally {
                pending.finish();
            }
        });
    }
}
