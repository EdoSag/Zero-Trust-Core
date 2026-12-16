package bz.zerotrust.core;

import android.content.Intent;
import android.net.Uri;

import java.util.ArrayList;
import java.util.List;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Invite links the app was opened with (https://zerotrust.bz/join/...,
 * such as a ZT Family circle or a ZT Fitness challenge), kept until the
 * unlocked app takes them, so a link opened while signed out or locked
 * still works after unlocking. Moved here from the identical copies in the
 * MainActivity of ZT Family, Fitness, Meds and Tasks.
 *
 * The app still declares which links open it (the App Links intent filter
 * in its AndroidManifest.xml); this only keeps the ones that did.
 */
final class ZtJoinLinks implements MethodChannel.MethodCallHandler {
    static final String CHANNEL = "bz.zerotrust.core/join_links";
    /** Marks a launch intent whose link was taken, so a rotation or a
     * return to the activity doesn't add it again. */
    static final String EXTRA_TAKEN = "bz.zerotrust.extra.JOIN_LINK_TAKEN";
    private static final int MAX_WAITING = 8;
    private static final int MAX_LENGTH = 8 * 1024;

    private MethodChannel channel;
    private final List<String> waiting = new ArrayList<>();

    ZtJoinLinks(BinaryMessenger messenger) {
        channel = new MethodChannel(messenger, CHANNEL);
        channel.setMethodCallHandler(this);
    }

    void dispose() {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    /** Whether [uri] is an invite link: https, zerotrust.bz, under /join. */
    static boolean isJoinLink(Uri uri) {
        if (uri == null) return false;
        if (!"https".equals(uri.getScheme())) return false;
        if (!"zerotrust.bz".equals(uri.getHost())) return false;
        final String path = uri.getPath();
        return path != null && (path.equals("/join") || path.startsWith("/join/"));
    }

    /** Keeps the invite link of [intent], if it has one. Never consumes the
     * intent: other plugins (app_links) may read it too. */
    void take(Intent intent) {
        if (intent == null || !Intent.ACTION_VIEW.equals(intent.getAction())) return;
        final Uri uri = intent.getData();
        if (!isJoinLink(uri)) return;
        try {
            if (intent.getBooleanExtra(EXTRA_TAKEN, false)) return;
            intent.putExtra(EXTRA_TAKEN, true);
        } catch (RuntimeException e) {
            // Extras another app made unreadable: still take the link once.
        }
        final String link = uri.toString();
        if (link.length() > MAX_LENGTH) return;
        if (waiting.size() >= MAX_WAITING) waiting.remove(0);
        waiting.add(link);
        if (channel != null) channel.invokeMethod("linksArrived", null);
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if ("takePending".equals(call.method)) {
            final List<String> out = new ArrayList<>(waiting);
            waiting.clear();
            result.success(out);
        } else {
            result.notImplemented();
        }
    }
}
