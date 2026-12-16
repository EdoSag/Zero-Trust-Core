package bz.zerotrust.core;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Sets the app's alarms again after a restart (Android forgets them), an
 * app update, a change of the clock or time zone, and when "Alarms &
 * reminders" is allowed (waiting alarms become exact). Then tells the
 * app's own restart receiver, if it named one.
 *
 * Off in the manifest, so an app that never sets an alarm is never woken
 * by it; {@link ZtAlarms} switches it on with the first alarm.
 */
public final class ZtAlarmRestartReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        final String action = intent.getAction();
        final Context app = context.getApplicationContext();
        final PendingResult pending = goAsync();
        ZtAlarms.IO.execute(() -> {
            try {
                ZtAlarms.restarted(app, action);
            } catch (RuntimeException e) {
                // Tried again on the next of these events, and when the app opens.
            } finally {
                pending.finish();
            }
        });
    }
}
