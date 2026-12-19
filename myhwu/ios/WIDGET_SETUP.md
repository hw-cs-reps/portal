# iOS home screen widget: one-time Xcode setup

The widget's code is in `ios/MyHwuWidget/MyHwuWidget.swift`. iOS widgets live
in their own extension target, which has to be added in Xcode on a Mac:

1. Open `ios/Runner.xcworkspace` in Xcode.
2. **File → New → Target… → Widget Extension.** Name it `MyHwuWidget`.
   Untick "Include Live Activity" and "Include Configuration App Intent".
   Click **Activate** when asked about the scheme.
3. Xcode creates a `MyHwuWidget` folder with sample files. Delete the sample
   Swift files it made (keep `Info.plist` and `Assets.xcassets`), then drag
   `ios/MyHwuWidget/MyHwuWidget.swift` into that group, ticking only the
   `MyHwuWidget` target.
4. Set the extension's deployment target to iOS 17 or later (the view uses
   `containerBackground`).
5. **App group** (so the app can hand the widget its data): select the
   **Runner** target → Signing & Capabilities → **+ Capability → App Groups**
   → add `group.io.adamalnajar.myhwuremastered`. Do the same for the
   **MyHwuWidget** target with the same group.
6. **Background Modes** (for new-mark checks): Runner target → + Capability →
   Background Modes → tick **Background fetch**. (Info.plist already has the
   `UIBackgroundModes` and `BGTaskSchedulerPermittedIdentifiers` entries.)
7. Check both targets use your team for signing, then run on a phone and add
   the widget from the home screen.

The group id must match `appGroupId` in `lib/services/widget_data.dart`.
