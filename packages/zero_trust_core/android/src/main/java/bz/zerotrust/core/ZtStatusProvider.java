package bz.zerotrust.core;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;

import java.util.Map;

/**
 * Answers another Zero-Trust app (ZT Privacy) that asks how this app is
 * protected on this phone: how soon it locks, fingerprint unlock, whether
 * screenshots are allowed. Nothing about the person's data.
 *
 * Only an app signed with the same key gets an answer; for any other app
 * the provider answers nothing. The values are the ones the app's Dart side
 * last published ({@link ZtStatus}), so an app that was never opened since
 * it was updated has none yet.
 */
public final class ZtStatusProvider extends ContentProvider {
    static final String PREFS = "bz.zerotrust.core.status";
    static final String AUTHORITY_SUFFIX = ".ztstatus";
    /** Bumped when the meaning of the answer changes. */
    static final String HOOK_VERSION = "1";
    private static final String[] COLUMNS = {"key", "value"};

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection,
                        String[] selectionArgs, String sortOrder) {
        final Context context = getContext();
        if (context == null) return null;
        final String caller;
        try {
            caller = getCallingPackage();
        } catch (SecurityException e) {
            return null;
        }
        if (caller == null || !sameSigner(context, caller)) return null;
        final MatrixCursor cursor = new MatrixCursor(COLUMNS);
        final SharedPreferences prefs =
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        for (Map.Entry<String, ?> entry : prefs.getAll().entrySet()) {
            cursor.addRow(new Object[]{entry.getKey(), String.valueOf(entry.getValue())});
        }
        cursor.addRow(new Object[]{"screenshots_allowed",
                String.valueOf(!ZtScreenGuard.isOn(context))});
        cursor.addRow(new Object[]{"hook", HOOK_VERSION});
        return cursor;
    }

    static boolean sameSigner(Context context, String packageName) {
        try {
            return context.getPackageManager()
                    .checkSignatures(context.getPackageName(), packageName)
                    == PackageManager.SIGNATURE_MATCH;
        } catch (RuntimeException e) {
            return false;
        }
    }

    @Override
    public String getType(Uri uri) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException();
    }
}
