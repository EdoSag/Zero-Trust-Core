package dev.sagron.zt_keyboard_pick;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.WeakHashMap;

import bz.zerotrust.core.ZtIntents;
import bz.zerotrust.core.ZtSameSigner;

/**
 * "Pick for the keyboard": another Zero-Trust app (ZT Keyboard's "Insert
 * from ZT apps" key and its card and code chips, ZT Browser's "Fill card",
 * ZT Time linking an entry) opens this app with
 * {@code bz.zerotrust.action.PICK_TEXT} and waits for one text. The user
 * unlocks this app as usual, taps what to hand over, and only that goes
 * back. Replaces the TextPick.kt of ZT Calendar, Contacts, Meds, Notes,
 * Tasks and Wallet, and ZT Authenticator's CodePick.kt.
 *
 * <p>Only another Zero-Trust app may ask: all of them are signed with the
 * same key, so the caller must be another app carrying this app's own
 * signature ({@link ZtSameSigner#trustedCaller}). Android names the caller
 * only for a screen started for a result, and only the screen's creation
 * is sure to be that request, so the check runs from the activity's
 * {@code onCreate}: the app calls {@link #onCreate(Activity)} there. Anyone
 * else is answered "nothing" and the screen closes before anything is
 * shown. A pick that arrives later ({@code onNewIntent}) is never taken:
 * the app ignores it ({@link #isPick}) and keeps its current intent.
 *
 * <p>The request is kept for that one screen until it is answered, and an
 * answer reaches only a screen that passed the check. What goes back
 * besides the text is limited to what the request asked for: the item only
 * with {@code WANT_ITEM}, card details only for a card request.
 */
public final class ZtKeyboardPick {
    private ZtKeyboardPick() {}

    /** The card details a "Fill card" answer may carry, after
     * {@link ZtIntents#EXTRA_CARD_PREFIX}. */
    public static final Set<String> CARD_KEYS = Collections.unmodifiableSet(new HashSet<>(
            Arrays.asList("NUMBER", "EXPIRY_MONTH", "EXPIRY_YEAR", "NAME", "CVV")));

    /** Checked requests, by the screen they came with. A screen that is
     * gone drops out by itself. Touched on the main thread only. */
    private static final Map<Activity, Map<String, Object>> checked = new WeakHashMap<>();

    /** Whether {@code intent} asks for a pick. */
    public static boolean isPick(Intent intent) {
        return intent != null && ZtIntents.ACTION_PICK_TEXT.equals(intent.getAction());
    }

    /**
     * Call from the activity's {@code onCreate}, after
     * {@code super.onCreate}, every time (a screen turned is created again
     * and checked again). Returns true when the screen was opened for a pick
     * by another Zero-Trust app: the Dart side then gets the request. A pick
     * from anyone else is answered "nothing" and the screen closes; false.
     * Not a pick: false, and nothing happens.
     */
    public static boolean onCreate(Activity activity) {
        if (activity == null) return false;
        checked.remove(activity);
        final Intent intent = activity.getIntent();
        if (!isPick(intent)) return false;
        final String caller = ZtSameSigner.trustedCaller(activity);
        if (caller == null) {
            activity.setResult(Activity.RESULT_CANCELED);
            activity.finish();
            return false;
        }
        checked.put(activity, describe(activity, intent));
        return true;
    }

    /** Whether {@code activity} holds a checked pick not yet answered. */
    public static boolean isPicking(Activity activity) {
        return activity != null && checked.containsKey(activity);
    }

    /**
     * What the checked pick of {@code activity} asks for, as the Dart side
     * reads it, or null when there is none: {@code wantsItem} (boolean),
     * {@code categories} (the known ones), {@code cardField},
     * {@code forPackage}, {@code forDomain} and {@code forAppLabel} (each
     * only when set).
     */
    public static Map<String, Object> request(Activity activity) {
        final Map<String, Object> request = activity == null ? null : checked.get(activity);
        return request == null ? null : new HashMap<>(request);
    }

    /** Answers "nothing" and closes the screen; see {@link #answer}. */
    public static boolean cancel(Activity activity) {
        return answer(activity, null, null);
    }

    /** Answers with {@code text} alone; see {@link #answer}. */
    public static boolean answer(Activity activity, String text) {
        return answer(activity, text, null);
    }

    /**
     * Answers the checked pick of {@code activity} with {@code text} and
     * closes the screen. Null or empty: "nothing". Returns false, and does
     * nothing, when the screen holds no checked pick (it was opened another
     * way, refused, or already answered).
     *
     * <p>{@code details} may add, and only goes back where the request
     * asked for it: {@code itemId}, {@code title}, {@code startMs},
     * {@code endMs} (with {@code WANT_ITEM}; nothing without an id);
     * {@code card}, a map of {@link #CARD_KEYS} to text (for a card
     * request); {@code validUntil} (epoch milliseconds, a one-time code).
     */
    public static boolean answer(Activity activity, String text, Map<String, ?> details) {
        if (activity == null) return false;
        final Map<String, Object> request = checked.remove(activity);
        if (request == null) return false;
        if (text == null || text.isEmpty()) {
            activity.setResult(Activity.RESULT_CANCELED);
        } else {
            activity.setResult(Activity.RESULT_OK, answerData(request, text, details));
        }
        activity.finish();
        return true;
    }

    static Intent answerData(Map<String, Object> request, String text, Map<String, ?> details) {
        final Intent data = new Intent().putExtra(ZtIntents.EXTRA_TEXT, text);
        if (details == null) return data;
        if (Boolean.TRUE.equals(request.get("wantsItem"))) {
            final String id = string(details.get("itemId"));
            if (id != null) {
                data.putExtra(ZtIntents.EXTRA_ITEM_ID, id);
                final String title = string(details.get("title"));
                if (title != null) data.putExtra(ZtIntents.EXTRA_TITLE, title);
                final Object start = details.get("startMs");
                if (start instanceof Number) {
                    data.putExtra(ZtIntents.EXTRA_START_MS, ((Number) start).longValue());
                }
                final Object end = details.get("endMs");
                if (end instanceof Number) {
                    data.putExtra(ZtIntents.EXTRA_END_MS, ((Number) end).longValue());
                }
            }
        }
        final Object categories = request.get("categories");
        final Object card = details.get("card");
        if (card instanceof Map && categories instanceof List
                && ((List<?>) categories).contains(ZtIntents.CATEGORY_CARD)) {
            for (Map.Entry<?, ?> entry : ((Map<?, ?>) card).entrySet()) {
                final Object key = entry.getKey();
                final String value = string(entry.getValue());
                if (CARD_KEYS.contains(key) && value != null) {
                    data.putExtra(ZtIntents.EXTRA_CARD_PREFIX + key, value);
                }
            }
        }
        final Object validUntil = details.get("validUntil");
        if (validUntil instanceof Number) {
            data.putExtra(ZtIntents.EXTRA_VALID_UNTIL, ((Number) validUntil).longValue());
        }
        return data;
    }

    private static Map<String, Object> describe(Activity activity, Intent intent) {
        final Map<String, Object> request = new HashMap<>();
        request.put("wantsItem", intent.getBooleanExtra(ZtIntents.EXTRA_WANT_ITEM, false));
        final List<String> categories = new ArrayList<>();
        if (intent.hasCategory(ZtIntents.CATEGORY_CARD)) categories.add(ZtIntents.CATEGORY_CARD);
        if (intent.hasCategory(ZtIntents.CATEGORY_ONE_TIME_CODE)) {
            categories.add(ZtIntents.CATEGORY_ONE_TIME_CODE);
        }
        request.put("categories", categories);
        // As sent: the Dart side takes only the known details.
        final String cardField = intent.getStringExtra(ZtIntents.EXTRA_CARD_FIELD);
        if (cardField != null) request.put("cardField", cardField);
        final String forPackage = trimmed(intent.getStringExtra(ZtIntents.EXTRA_FOR_PACKAGE));
        if (forPackage != null) {
            request.put("forPackage", forPackage);
            final String label = appLabel(activity, forPackage);
            if (label != null) request.put("forAppLabel", label);
        }
        final String forDomain = trimmed(intent.getStringExtra(ZtIntents.EXTRA_FOR_DOMAIN));
        if (forDomain != null) request.put("forDomain", forDomain);
        return request;
    }

    /** The app's name as the launcher shows it, or null when it can't be read. */
    private static String appLabel(Activity activity, String packageName) {
        try {
            final PackageManager pm = activity.getPackageManager();
            return trimmed(pm.getApplicationLabel(pm.getApplicationInfo(packageName, 0)).toString());
        } catch (Exception e) {
            return null;
        }
    }

    private static String trimmed(String value) {
        if (value == null) return null;
        final String t = value.trim();
        return t.isEmpty() ? null : t;
    }

    private static String string(Object value) {
        return value instanceof String && !((String) value).isEmpty() ? (String) value : null;
    }
}
