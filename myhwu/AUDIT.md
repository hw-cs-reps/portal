# MyHWU app audit

December 2026. Covers the Flutter app in this folder on Android, iOS, Windows
and Linux. The checks: reading the code (sign-in, cookies, network calls,
storage, notifications, the AI helper), the automated tests, and Android and
Linux builds. Nothing here was tried with real university accounts.

## Fixed in this round

| # | Severity | Problem | Fix |
|---|----------|---------|-----|
| 1 | High | **"Erase everything" left the Microsoft sign-in behind.** It removed the Canvas, Timetable and Self Service cookies, but not Microsoft's. Anyone opening MyHWU next on that device (a shared PC, a lent phone) could sign straight back in to the student's accounts. | Erase now clears every cookie, the in-app browser's saved site data and its cache (`PortalService.forgetAllSignIns`). |
| 2 | Medium | **The Canvas login cookie could go to another site.** When loading long lists, the app followed Canvas's "next page" link to *any* address, sending the student's Canvas cookie along. A bad or tampered link would have handed over their session. | It only follows `https://canvas.hw.ac.uk` links now. Tested. |
| 3 | Medium | **Marks showed on the lock screen.** New-mark alerts include the mark, so anyone near a locked phone could read it. | The alert channel is marked private: Android hides the text until the phone is unlocked. |
| 4 | Medium | **Android backup copied personal data.** With Android's default cloud backup on, timetable, grades and settings went into the student's Google backup. A restore would also have broken the saved AI keys, which can't be decrypted on a new phone. | Backup is turned off (`allowBackup="false"`). |
| 5 | Low | The "Sign out of Canvas" dialog said it removed the login from the phone. The Microsoft session stays, so signing back in is one tap. | The wording now says so and points to Erase everything. |
| 6 | Low | The desktop apps had Flutter's default name and icon. | Named "MyHWU", with an icon made from the crest. |

These were also found and fixed earlier in this batch of work, through the new screen tests:
- the add-exam and API-key dialogs crashed while closing;
- the chat's "Thinking…" line overflowed;
- a course that hides its Files area caused an unhandled error;
- the class details sheet didn't fit on small phones.

## Still open

### Should fix before a public release
- **Phone app icon:** Android and iOS still use Flutter's default logo. The crest icon made for desktop (`windows/runner/resources/app_icon.ico`, `linux/runner/myhwu.png`) can be reused for them.
- **Beta dependencies:**
  - Sign-in relies on `flutter_inappwebview` 6.2.0-beta.3. Its Windows part is 0.7.0-beta and its Linux part is 0.1.0-beta.
  - `home_widget` and `workmanager` show the Kotlin Gradle Plugin warning; they are already on their latest versions.
  - Pin these versions and watch for stable releases.
- **Unencrypted data on computers:** the timetable, grades and settings are kept in the app's normal storage. On a phone the system sandbox protects that. On a computer, any program running as the same user can read it. On shared machines, students should use their own login and Erase everything when done. Encrypting this store is the proper fix.
- **No CI.** The tests (88 at the time of writing) only run by hand. A GitHub Actions job running `flutter analyze` and `flutter test` on each push would catch problems early.

### Can break without warning
- **Timetable sync** reads the class list that Timetable Explorer's own page downloads (`timetableexplorer-api.hw.ac.uk/activity/...`). If the university changes that page or its address, sync stops. The app shows "didn't send your timetable in time", but nobody is told.
- **Canvas and Self Service** use the student's browser session, not an official access key. Changes to the university's sign-in setup could break them.

### Not checked yet
- Real accounts: Canvas modules and files, Timetable Explorer groups, mark alerts, all four AI providers.
- iOS: needs a Mac to build. The widget, app group and background fetch need the Xcode steps in `ios/WIDGET_SETUP.md`.
- Linux: builds and starts on Arch (WPE WebKit 2.54, Nvidia). Signing in through the in-app browser hasn't been tried yet. It needed `libwpe-git` from the AUR and two workarounds in `linux/CMakeLists.txt`; remove them once `flutter_inappwebview_linux` supports WebKit 2.54.
- Linux graphics: on laptops with Intel or AMD plus Nvidia, WPE WebKit picked the Nvidia card and its page renderer crashed, so sign-in pages stayed blank. `linux/runner/main.cc` now points it at the other card (`WPE_DRM_DEVICE`). Computers with *only* an Nvidia card haven't been tried. If pages are blank there, start MyHWU with `LIBGL_ALWAYS_SOFTWARE=1`.
- Linux page drawing: the plugin couldn't show WebKit 2.54's GPU-drawn pages (black or blank, even though frames arrived). `linux/runner/my_application.cc` makes only the sign-in browser draw in software (`LIBGL_ALWAYS_SOFTWARE`, set after MyHWU's own window has started on the GPU). Checked: the real Heriot-Watt sign-in page appears. `MYHWU_WEBVIEW_GPU=1` turns GPU drawing back on, for testing newer plugin versions.
- Windows: needs a Windows PC to build. Scheduled reminders use Windows notifications for apps without an installer; confirm they appear.
- Accessibility: there's a reduced-motion check and screen-reader labels on the main controls. A full TalkBack, VoiceOver and keyboard-only pass hasn't been done, and dark-mode colour contrast hasn't been measured.

### Worth knowing
- **AI and course materials:** the study helper sends the slides and notes the student picks to the AI provider they choose. The app says this on screen. Some lecturers or university rules may not allow uploading course material to AI services; that's the student's call, and an in-app note could remind them.
- **Community content** (links, guides, MyHWU announcements) is downloaded from the GitHub repo. Whoever can push to the repo controls what appears there. Links open in the normal browser, never inside the signed-in browser.
- **Linux reminders** only appear while MyHWU is running, because Linux can't hold them for a closed app. Closing the window quits the app; a tray icon would let it keep running.
- **No crash reporting or analytics.** That's by design, for privacy, so bugs only arrive through user reports.

## What looked right
- Passwords are never seen. Sign-in happens on the real Microsoft and Heriot-Watt pages, and no code reads or fills sign-in fields.
- The timetable capture script only runs on `timetableexplorer.hw.ac.uk` and only reads the two class-list responses.
- Canvas requests are read-only (GET), and the cookie is only sent to Canvas. With fix #2, that includes paging.
- Downloaded files are fetched with Canvas's own short-lived link, without the cookie.
- AI keys sit in the system keychain or keyring and only go to their own provider. OpenAI requests ask for nothing to be stored (`store: false`).
- Notifications and reminders are created on the device; there's no MyHWU server.
