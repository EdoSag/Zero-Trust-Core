/// The names Zero-Trust apps use when one opens another on Android: intent
/// actions, categories, extras and manifest meta-data.
///
/// Each is a contract with every app already on people's phones, so a name
/// here is never changed or reused; a new meaning gets a new name. The same
/// list is in Java as `bz.zerotrust.core.ZtIntents`, for the apps' Android
/// code; a test checks the two match. Names one app uses only with itself
/// (the core's alarm extras, invite links it has taken) are not listed.
abstract final class ZtIntents {
  // Actions.

  /// Asks an app to let the user pick a text (ZT Keyboard's "Insert from ZT
  /// apps" key, its card and code chips, ZT Browser's "Fill card", ZT Time
  /// linking an entry). Answered with [extraText].
  static const actionPickText = 'bz.zerotrust.action.PICK_TEXT';

  /// Opens the item [extraItemId] names, once the app is unlocked.
  static const actionOpenItem = 'bz.zerotrust.action.OPEN_ITEM';

  /// Asks ZT Time to log time for an item.
  static const actionTrackTime = 'bz.zerotrust.action.TRACK_TIME';

  /// ZT Assist hands an action to the app that owns the data (zt_actions).
  static const actionRun = 'bz.zerotrust.action.RUN';

  /// ZT Phone asks ZT Meds for a Medical ID.
  static const actionReadMedicalId = 'bz.zerotrust.action.READ_MEDICAL_ID';

  // Categories of a PICK_TEXT request.

  /// One detail of a payment card (ZT Wallet), named by [extraCardField].
  static const categoryCard = 'bz.zerotrust.category.CARD';

  /// A one-time code (ZT Authenticator).
  static const categoryOneTimeCode = 'bz.zerotrust.category.ONE_TIME_CODE';

  // Extras.

  /// The picked text, in a PICK_TEXT answer.
  static const extraText = 'bz.zerotrust.extra.TEXT';

  /// In a PICK_TEXT request: the asker (ZT Time) wants the item itself too.
  static const extraWantItem = 'bz.zerotrust.extra.WANT_ITEM';
  static const extraItemId = 'bz.zerotrust.extra.ITEM_ID';
  static const extraTitle = 'bz.zerotrust.extra.TITLE';

  /// Epoch milliseconds.
  static const extraStartMs = 'bz.zerotrust.extra.START_MS';

  /// Epoch milliseconds.
  static const extraEndMs = 'bz.zerotrust.extra.END_MS';

  /// A task's due day, handed to ZT Tasks (ZT Privacy).
  static const extraDue = 'bz.zerotrust.extra.DUE';

  /// The app a one-time code will be typed into (its package name).
  static const extraForPackage = 'bz.zerotrust.extra.FOR_PACKAGE';

  /// The site a one-time code will be typed into, when known.
  static const extraForDomain = 'bz.zerotrust.extra.FOR_DOMAIN';

  /// When a picked one-time code stops working, epoch milliseconds.
  static const extraValidUntil = 'bz.zerotrust.extra.VALID_UNTIL';

  /// Which card detail a [categoryCard] request wants.
  static const extraCardField = 'bz.zerotrust.extra.CARD_FIELD';

  /// Prefix of the card details in a "Fill card" answer (`CARD_NUMBER`,
  /// `CARD_EXPIRY_MONTH`, `CARD_EXPIRY_YEAR`, `CARD_NAME`, `CARD_CVV`).
  static const extraCardPrefix = 'bz.zerotrust.extra.CARD_';

  /// The Medical ID card ZT Meds hands to ZT Phone.
  static const extraMedicalId = 'bz.zerotrust.extra.MEDICAL_ID';

  /// A ZT Assist action call and its answer (zt_actions).
  static const extraActionCall = 'bz.zerotrust.extra.ACTION_CALL';
  static const extraActionResult = 'bz.zerotrust.extra.ACTION_RESULT';

  /// "Sign in once per phone" (S-2) messages between apps.
  static const extraHandoff = 'bz.zerotrust.extra.HANDOFF';
  static const extraHandoffFrom = 'bz.zerotrust.extra.HANDOFF_FROM';
  static const extraHandoffMode = 'bz.zerotrust.extra.HANDOFF_MODE';
  static const extraHandoffPayload = 'bz.zerotrust.extra.HANDOFF_PAYLOAD';
  static const extraHandoffAt = 'bz.zerotrust.extra.HANDOFF_AT';

  // Activity meta-data.

  /// The ZT Assist action ids an app takes, comma-separated.
  static const metaActions = 'bz.zerotrust.actions';

  /// The newest ZT Assist action contract an app speaks.
  static const metaActionsProtocol = 'bz.zerotrust.actions.protocol';

  /// Every name above by its Java constant's name, for the test that keeps
  /// the two lists the same.
  static const Map<String, String> all = {
    'ACTION_PICK_TEXT': actionPickText,
    'ACTION_OPEN_ITEM': actionOpenItem,
    'ACTION_TRACK_TIME': actionTrackTime,
    'ACTION_RUN': actionRun,
    'ACTION_READ_MEDICAL_ID': actionReadMedicalId,
    'CATEGORY_CARD': categoryCard,
    'CATEGORY_ONE_TIME_CODE': categoryOneTimeCode,
    'EXTRA_TEXT': extraText,
    'EXTRA_WANT_ITEM': extraWantItem,
    'EXTRA_ITEM_ID': extraItemId,
    'EXTRA_TITLE': extraTitle,
    'EXTRA_START_MS': extraStartMs,
    'EXTRA_END_MS': extraEndMs,
    'EXTRA_DUE': extraDue,
    'EXTRA_FOR_PACKAGE': extraForPackage,
    'EXTRA_FOR_DOMAIN': extraForDomain,
    'EXTRA_VALID_UNTIL': extraValidUntil,
    'EXTRA_CARD_FIELD': extraCardField,
    'EXTRA_CARD_PREFIX': extraCardPrefix,
    'EXTRA_MEDICAL_ID': extraMedicalId,
    'EXTRA_ACTION_CALL': extraActionCall,
    'EXTRA_ACTION_RESULT': extraActionResult,
    'EXTRA_HANDOFF': extraHandoff,
    'EXTRA_HANDOFF_FROM': extraHandoffFrom,
    'EXTRA_HANDOFF_MODE': extraHandoffMode,
    'EXTRA_HANDOFF_PAYLOAD': extraHandoffPayload,
    'EXTRA_HANDOFF_AT': extraHandoffAt,
    'META_ACTIONS': metaActions,
    'META_ACTIONS_PROTOCOL': metaActionsProtocol,
  };
}
