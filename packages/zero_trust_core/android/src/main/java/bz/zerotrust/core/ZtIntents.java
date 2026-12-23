package bz.zerotrust.core;

/**
 * The names Zero-Trust apps use when one opens another: intent actions,
 * categories, extras and manifest meta-data. Each is a contract with every
 * app already on people's phones, so a name here is never changed or reused;
 * a new meaning gets a new name.
 *
 * <p>The same list is in Dart as {@code ZtIntents}
 * (lib/src/platform/zt_intents.dart); a test checks the two match.
 * Names one app uses only with itself (the core's alarm extras, invite
 * links it has taken) are not listed.
 */
public final class ZtIntents {
    private ZtIntents() {}

    // Actions.

    /** Asks an app to let the user pick a text (ZT Keyboard's "Insert from
     * ZT apps" key, its card and code chips, ZT Browser's "Fill card", ZT
     * Time linking an entry). Answered with {@link #EXTRA_TEXT}. */
    public static final String ACTION_PICK_TEXT = "bz.zerotrust.action.PICK_TEXT";
    /** Opens the item {@link #EXTRA_ITEM_ID} names (a task, an event, a time
     * entry), once the app is unlocked. */
    public static final String ACTION_OPEN_ITEM = "bz.zerotrust.action.OPEN_ITEM";
    /** Asks ZT Time to log time for an item ({@link #EXTRA_ITEM_ID},
     * {@link #EXTRA_TITLE}, {@link #EXTRA_START_MS}, {@link #EXTRA_END_MS}). */
    public static final String ACTION_TRACK_TIME = "bz.zerotrust.action.TRACK_TIME";
    /** ZT Assist hands an action to the app that owns the data
     * ({@link #EXTRA_ACTION_CALL}, answered with {@link #EXTRA_ACTION_RESULT}). */
    public static final String ACTION_RUN = "bz.zerotrust.action.RUN";
    /** ZT Phone asks ZT Meds for a Medical ID ({@link #EXTRA_MEDICAL_ID}). */
    public static final String ACTION_READ_MEDICAL_ID = "bz.zerotrust.action.READ_MEDICAL_ID";

    // Categories of a PICK_TEXT request.

    /** One detail of a payment card (ZT Wallet), named by
     * {@link #EXTRA_CARD_FIELD}. */
    public static final String CATEGORY_CARD = "bz.zerotrust.category.CARD";
    /** A one-time code (ZT Authenticator). */
    public static final String CATEGORY_ONE_TIME_CODE = "bz.zerotrust.category.ONE_TIME_CODE";

    // Extras.

    /** The picked text, in a PICK_TEXT answer. */
    public static final String EXTRA_TEXT = "bz.zerotrust.extra.TEXT";
    /** In a PICK_TEXT request: the asker (ZT Time) wants the item itself too,
     * as {@link #EXTRA_ITEM_ID} and {@link #EXTRA_TITLE}. */
    public static final String EXTRA_WANT_ITEM = "bz.zerotrust.extra.WANT_ITEM";
    public static final String EXTRA_ITEM_ID = "bz.zerotrust.extra.ITEM_ID";
    public static final String EXTRA_TITLE = "bz.zerotrust.extra.TITLE";
    /** Epoch milliseconds, as a long. */
    public static final String EXTRA_START_MS = "bz.zerotrust.extra.START_MS";
    /** Epoch milliseconds, as a long. */
    public static final String EXTRA_END_MS = "bz.zerotrust.extra.END_MS";
    /** A task's due day, handed to ZT Tasks (ZT Privacy). */
    public static final String EXTRA_DUE = "bz.zerotrust.extra.DUE";
    /** The app a one-time code will be typed into (its package name). */
    public static final String EXTRA_FOR_PACKAGE = "bz.zerotrust.extra.FOR_PACKAGE";
    /** The site a one-time code will be typed into, when known. */
    public static final String EXTRA_FOR_DOMAIN = "bz.zerotrust.extra.FOR_DOMAIN";
    /** When a picked one-time code stops working, epoch milliseconds. */
    public static final String EXTRA_VALID_UNTIL = "bz.zerotrust.extra.VALID_UNTIL";
    /** Which card detail a {@link #CATEGORY_CARD} request wants: number,
     * expiry, expiryMonth, expiryYear, cvv, name, or all. */
    public static final String EXTRA_CARD_FIELD = "bz.zerotrust.extra.CARD_FIELD";
    /** Prefix of the card details in a "Fill card" answer: CARD_NUMBER,
     * CARD_EXPIRY_MONTH, CARD_EXPIRY_YEAR, CARD_NAME, CARD_CVV. */
    public static final String EXTRA_CARD_PREFIX = "bz.zerotrust.extra.CARD_";
    /** The Medical ID card ZT Meds hands to ZT Phone. */
    public static final String EXTRA_MEDICAL_ID = "bz.zerotrust.extra.MEDICAL_ID";
    /** A ZT Assist action call and its answer (zt_actions). */
    public static final String EXTRA_ACTION_CALL = "bz.zerotrust.extra.ACTION_CALL";
    public static final String EXTRA_ACTION_RESULT = "bz.zerotrust.extra.ACTION_RESULT";
    /** "Sign in once per phone" (S-2) messages between apps. */
    public static final String EXTRA_HANDOFF = "bz.zerotrust.extra.HANDOFF";
    public static final String EXTRA_HANDOFF_FROM = "bz.zerotrust.extra.HANDOFF_FROM";
    public static final String EXTRA_HANDOFF_MODE = "bz.zerotrust.extra.HANDOFF_MODE";
    public static final String EXTRA_HANDOFF_PAYLOAD = "bz.zerotrust.extra.HANDOFF_PAYLOAD";
    public static final String EXTRA_HANDOFF_AT = "bz.zerotrust.extra.HANDOFF_AT";

    // Activity meta-data.

    /** The ZT Assist action ids an app takes, comma-separated. */
    public static final String META_ACTIONS = "bz.zerotrust.actions";
    /** The newest ZT Assist action contract an app speaks. */
    public static final String META_ACTIONS_PROTOCOL = "bz.zerotrust.actions.protocol";
}
