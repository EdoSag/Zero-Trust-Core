# zt_actions

Lets ZT Assist hand an action, such as "add a task" or "log a dose", to the
Zero-Trust app that owns the data, and lets the app answer. The app checks
the details again, shows its own filled preview and saves only after the
user's tap. ZT Assist never writes another app's data. See the "ZT Assist
actions" section of the repository README for the manifest lines and the
code an app adds.

`ZtActionCatalog` is the one list of actions and their details, shared by
ZT Assist and the apps. Ids are never renamed or reused.

The hand-over is an Android activity result, like ZT Keyboard's Insert
protocol: ZT Assist starts the app's main screen with
`bz.zerotrust.action.RUN`. The app takes a call only from
`dev.sagron.zerotrustassist` signed with its own key, and ZT Assist hands
calls only to apps signed with its own key. The extra and meta-data names
in `ZtActionsPlugin.java` are a contract with every app: change them
everywhere.

Tests use `FakeZtActions` from `package:zt_actions/testing.dart`.
