import 'action.dart';

const _text = ZtFieldType.text;

/// Every action ZT Assist knows, in one list shared by ZT Assist and the
/// apps. Ids are never renamed or reused; a changed meaning gets a new id.
///
/// Left out on purpose: deleting anything, Authenticator codes, Wallet
/// cards, private conversations, locked notes, and advice of any kind in
/// Meds.
abstract final class ZtActionCatalog {
  // ZT Clock: the standard Android alarm and timer requests, which it
  // already answers. Allowed while locked: they show nothing personal.
  static const setAlarm = ZtActionSpec(
    id: 'clock.setAlarm',
    appId: 'clock',
    route: ZtActionRoute.android,
    label: ZtActionWords('Set alarm', 'כיוון שעון מעורר'),
    hint: 'Set an alarm for a time of day.',
    fields: [
      ZtActionField('time', ZtFieldType.time, required: true),
      ZtActionField('label', _text),
    ],
    whileLocked: true,
  );

  static const setTimer = ZtActionSpec(
    id: 'clock.setTimer',
    appId: 'clock',
    route: ZtActionRoute.android,
    label: ZtActionWords('Start timer', 'הפעלת טיימר'),
    hint: 'Start a countdown timer for a length of time.',
    fields: [
      ZtActionField('seconds', ZtFieldType.seconds, required: true),
      ZtActionField('label', _text),
    ],
    whileLocked: true,
  );

  static const stopAlarm = ZtActionSpec(
    id: 'clock.stopAlarm',
    appId: 'clock',
    route: ZtActionRoute.android,
    label: ZtActionWords('Stop alarm', 'כיבוי השעון המעורר'),
    hint: 'Stop the alarm that is ringing now.',
    whileLocked: true,
  );

  static const snoozeAlarm = ZtActionSpec(
    id: 'clock.snoozeAlarm',
    appId: 'clock',
    route: ZtActionRoute.android,
    label: ZtActionWords('Snooze', 'נודניק'),
    hint: 'Snooze the alarm that is ringing now.',
    whileLocked: true,
  );

  static const showAlarms = ZtActionSpec(
    id: 'clock.showAlarms',
    appId: 'clock',
    route: ZtActionRoute.android,
    label: ZtActionWords('Show alarms', 'הצגת השעונים המעוררים'),
    hint: 'Open the list of alarms.',
  );

  // ZT Phone and ZT Messages: they open filled in; the user taps Call or
  // Send there.
  static const call = ZtActionSpec(
    id: 'phone.call',
    appId: 'phone',
    route: ZtActionRoute.android,
    label: ZtActionWords('Call', 'שיחה'),
    hint: 'Call a person or a phone number.',
    fields: [
      ZtActionField('contact', ZtFieldType.contact),
      ZtActionField('number', ZtFieldType.phoneNumber),
    ],
  );

  static const text = ZtActionSpec(
    id: 'messages.text',
    appId: 'messages',
    route: ZtActionRoute.android,
    label: ZtActionWords('Text', 'הודעה'),
    hint: 'Write a text message to a person or a phone number.',
    fields: [
      ZtActionField('contact', ZtFieldType.contact),
      ZtActionField('number', ZtFieldType.phoneNumber),
      ZtActionField('body', _text),
    ],
  );

  static const search = ZtActionSpec(
    id: 'browser.search',
    appId: 'browser',
    route: ZtActionRoute.android,
    label: ZtActionWords('Search the web', 'חיפוש ברשת'),
    hint: 'Search the web for something.',
    fields: [ZtActionField('query', _text, required: true)],
  );

  static const openApp = ZtActionSpec(
    id: 'suite.open',
    appId: 'assist',
    route: ZtActionRoute.android,
    label: ZtActionWords('Open app', 'פתיחת אפליקציה'),
    hint: 'Open one of the Zero-Trust apps.',
    fields: [ZtActionField('app', ZtFieldType.app, required: true)],
  );

  // Hand-overs: the app shows its own filled preview and saves on a tap.
  static const addTask = ZtActionSpec(
    id: 'tasks.add',
    appId: 'tasks',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Add task', 'הוספת משימה'),
    hint: 'Add a to-do or a reminder, with an optional day and time.',
    fields: [
      ZtActionField('title', _text, required: true),
      ZtActionField('date', ZtFieldType.date),
      ZtActionField('time', ZtFieldType.time),
      ZtActionField('list', _text),
    ],
  );

  static const completeTask = ZtActionSpec(
    id: 'tasks.complete',
    appId: 'tasks',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Mark task done', 'סימון משימה כבוצעה'),
    hint: 'Mark an existing to-do as done.',
    fields: [ZtActionField('title', _text, required: true)],
  );

  static const tasksDue = ZtActionSpec(
    id: 'tasks.due',
    appId: 'tasks',
    route: ZtActionRoute.read,
    label: ZtActionWords('Tasks due', 'משימות לביצוע'),
    hint: 'List to-dos that are due on a day or overdue.',
    fields: [ZtActionField('date', ZtFieldType.date)],
  );

  static const addEvent = ZtActionSpec(
    id: 'calendar.add',
    appId: 'calendar',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Add event', 'הוספת אירוע'),
    hint: 'Add a meeting or an appointment to the calendar.',
    fields: [
      ZtActionField('title', _text, required: true),
      ZtActionField('date', ZtFieldType.date, required: true),
      ZtActionField('time', ZtFieldType.time),
      ZtActionField('minutes', ZtFieldType.minutes),
      ZtActionField('place', _text),
    ],
  );

  static const agenda = ZtActionSpec(
    id: 'calendar.agenda',
    appId: 'calendar',
    route: ZtActionRoute.read,
    label: ZtActionWords('Calendar', 'יומן'),
    hint: 'Say what is on the calendar on a day.',
    fields: [ZtActionField('date', ZtFieldType.date)],
  );

  static const addNote = ZtActionSpec(
    id: 'notes.add',
    appId: 'notes',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('New note', 'פתק חדש'),
    hint: 'Write down a new note.',
    fields: [
      ZtActionField('text', _text, required: true),
      ZtActionField('title', _text),
    ],
  );

  static const appendNote = ZtActionSpec(
    id: 'notes.append',
    appId: 'notes',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Add to note', 'הוספה לפתק'),
    hint: 'Add a line or an item to an existing note or list, such as a '
        'shopping list.',
    fields: [
      ZtActionField('note', _text, required: true),
      ZtActionField('text', _text, required: true),
    ],
  );

  static const findNote = ZtActionSpec(
    id: 'notes.find',
    appId: 'notes',
    route: ZtActionRoute.read,
    label: ZtActionWords('Find note', 'חיפוש פתק'),
    hint: 'Find a note by its title or words in it.',
    fields: [ZtActionField('query', _text, required: true)],
  );

  static const logDose = ZtActionSpec(
    id: 'meds.logDose',
    appId: 'meds',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Log dose', 'רישום נטילה'),
    hint: 'Record that a medicine was taken now.',
    fields: [ZtActionField('medicine', _text, required: true)],
  );

  static const nextDose = ZtActionSpec(
    id: 'meds.next',
    appId: 'meds',
    route: ZtActionRoute.read,
    label: ZtActionWords('Next dose', 'המנה הבאה'),
    hint: 'Say when the next medicine dose is due.',
    fields: [ZtActionField('medicine', _text)],
  );

  static const findContact = ZtActionSpec(
    id: 'contacts.find',
    appId: 'contacts',
    route: ZtActionRoute.read,
    label: ZtActionWords('Contact details', 'פרטי איש קשר'),
    hint: "Look up a person's phone number, email or birthday.",
    fields: [ZtActionField('contact', ZtFieldType.contact, required: true)],
  );

  static const addContact = ZtActionSpec(
    id: 'contacts.add',
    appId: 'contacts',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Add contact', 'הוספת איש קשר'),
    hint: 'Save a new person with a phone number or an email.',
    fields: [
      ZtActionField('name', _text, required: true),
      ZtActionField('number', ZtFieldType.phoneNumber),
      ZtActionField('email', _text),
    ],
  );

  static const startTimeTracking = ZtActionSpec(
    id: 'time.start',
    appId: 'time',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Start tracking', 'התחלת מדידה'),
    hint: 'Start tracking work time on a project.',
    fields: [ZtActionField('project', _text)],
  );

  static const stopTimeTracking = ZtActionSpec(
    id: 'time.stop',
    appId: 'time',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Stop tracking', 'עצירת מדידה'),
    hint: 'Stop tracking work time.',
  );

  static const logWeight = ZtActionSpec(
    id: 'fitness.logWeight',
    appId: 'fitness',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Log weight', 'רישום משקל'),
    hint: 'Record body weight in kilograms.',
    fields: [ZtActionField('kilograms', ZtFieldType.number, required: true)],
  );

  static const logWorkout = ZtActionSpec(
    id: 'fitness.logWorkout',
    appId: 'fitness',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Log workout', 'רישום אימון'),
    hint: 'Record a workout such as a run or a walk, with its length.',
    fields: [
      ZtActionField('kind', _text, required: true),
      ZtActionField('minutes', ZtFieldType.minutes),
    ],
  );

  static const completeQuest = ZtActionSpec(
    id: 'quests.complete',
    appId: 'quests',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Complete quest', 'השלמת משימה יומית'),
    hint: "Mark one of today's habits or quests as done.",
    fields: [ZtActionField('quest', _text, required: true)],
  );

  static const switchDevice = ZtActionSpec(
    id: 'home.switch',
    appId: 'home',
    route: ZtActionRoute.handOver,
    label: ZtActionWords('Switch device', 'הפעלת מכשיר'),
    hint: 'Turn a smart home device, such as a light or a plug, on or off.',
    fields: [
      ZtActionField('device', _text, required: true),
      ZtActionField('on', ZtFieldType.yesNo, required: true),
    ],
  );

  /// All of them, in the order they are offered to the model.
  static const List<ZtActionSpec> all = [
    setAlarm,
    setTimer,
    stopAlarm,
    snoozeAlarm,
    showAlarms,
    call,
    text,
    search,
    openApp,
    addTask,
    completeTask,
    tasksDue,
    addEvent,
    agenda,
    addNote,
    appendNote,
    findNote,
    logDose,
    nextDose,
    findContact,
    addContact,
    startTimeTracking,
    stopTimeTracking,
    logWeight,
    logWorkout,
    completeQuest,
    switchDevice,
  ];

  /// The action with [id], or null for one this version does not know.
  static ZtActionSpec? byId(String id) {
    for (final spec in all) {
      if (spec.id == id) return spec;
    }
    return null;
  }
}
