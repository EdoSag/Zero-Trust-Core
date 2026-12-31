# zt_keyboard_pick example

Not an app to use: CI's `zt_keyboard_pick_android` job adds an Android
shell (`flutter create`), a MainActivity that calls
`ZtKeyboardPick.onCreate` as the apps do, and builds it, so the plugin's
Java is compiled against the core's `ZtSameSigner` and `ZtIntents` the way
an app build does it.
