package bz.zerotrust.core;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * After a restart, before the first unlock: sets again the alarms that
 * must ring then (a wake-up alarm on a phone that restarted overnight and
 * waits for its PIN, as in ZT Clock).
 *
 * Off in the manifest; on only while such an alarm is set, or the app's
 * restart receiver asked to hear of this restart too.
 */
public final class ZtAlarmLockedBootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_LOCKED_BOOT_COMPLETED.equals(intent.getAction())) return;
        final PendingResult pending = goAsync();
        ZtAlarms.IO.execute(() -> {
            try {
                ZtAlarms.restarted(context, Intent.ACTION_LOCKED_BOOT_COMPLETED);
            } catch (RuntimeException e) {
                // BOOT_COMPLETED tries again after the unlock.
            } finally {
                pending.finish();
            }
        });
    }
}
