package bz.zerotrust.core;

import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Process;

/**
 * The one check every Zero-Trust app makes before it trusts another app:
 * is it signed with this app's own key? All Zero-Trust apps share one key,
 * so that is what makes an app "one of ours". Apps and the other Core
 * plugins call this instead of keeping their own copy.
 *
 * <p>The check is {@link PackageManager#checkSignatures(String, String)}:
 * the other app's current signers must be exactly this app's. It does not
 * use the signing-certificate history (API 28+ {@code hasSigningCertificate}),
 * which would also accept an app that has since moved to another key. Any
 * error (no such app, a package manager that throws) reads as "not ours".
 */
public final class ZtSameSigner {
    private ZtSameSigner() {}

    /**
     * Whether {@code packageName} is installed and signed with exactly this
     * app's key. This app itself counts; see {@link #isSibling} for "another
     * app". False for null and on any error.
     */
    public static boolean matches(Context context, String packageName) {
        if (context == null || packageName == null || packageName.isEmpty()) return false;
        try {
            return context.getPackageManager()
                    .checkSignatures(context.getPackageName(), packageName)
                    == PackageManager.SIGNATURE_MATCH;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * Whether {@code packageName} is another installed app (not this one)
     * signed with exactly this app's key. False for null and on any error.
     */
    public static boolean isSibling(Context context, String packageName) {
        if (context == null || packageName == null) return false;
        if (packageName.equals(context.getPackageName())) return false;
        return matches(context, packageName);
    }

    /**
     * Whether the app running as {@code uid} (for example a bound service's
     * {@code Message.sendingUid}) is signed with exactly this app's key. This
     * app's own uid counts. False on any error.
     */
    public static boolean matchesUid(Context context, int uid) {
        if (uid == Process.myUid()) return true;
        if (context == null) return false;
        try {
            return context.getPackageManager().checkSignatures(Process.myUid(), uid)
                    == PackageManager.SIGNATURE_MATCH;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * The app that opened {@code activity} for a result, when it is another
     * app signed with this app's key; null otherwise.
     *
     * <p>Call it from the activity's {@code onCreate}. Android names the
     * caller only for a screen started with {@code startActivityForResult},
     * and the caller cannot fake it; an intent that reaches the screen later
     * ({@code onNewIntent}) says nothing about who sent it.
     */
    public static String trustedCaller(Activity activity) {
        if (activity == null) return null;
        final String caller;
        try {
            caller = activity.getCallingPackage();
        } catch (Exception e) {
            return null;
        }
        return isSibling(activity, caller) ? caller : null;
    }
}
