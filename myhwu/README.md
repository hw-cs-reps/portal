# MyHWU (app)

The unofficial MyHWU app for Heriot-Watt students: timetable, Canvas deadlines
and marks, announcements, course files, reminders and an optional AI study
helper. It runs on **Android, iOS, Windows and Linux** from one Flutter codebase.

Students sign in on the real university pages inside the app. MyHWU never sees
passwords, has no server, and keeps everything on the device.

## What works where

| | Android | iOS | Windows | Linux |
|---|---|---|---|---|
| Sign-in, Canvas, timetable, search | ✓ | ✓ | ✓ | ✓ |
| Class and deadline reminders | ✓ | ✓ | ✓ | while MyHWU is open |
| New-mark alerts | in the background | in the background | while open (checks every 30 min) | while open |
| Course files | ✓ | ✓ | opens in the default app | opens in the default app |
| Timetable in your calendar | synced calendar, or .ics | synced calendar, or .ics | .ics export | .ics export |
| Home screen widget | ✓ | after Xcode setup | – | – |
| Study helper | share to the AI app, or API key | share to the AI app, or API key | study pack folder, or API key | study pack folder, or API key |

On wide windows the tabs move to a side rail, pages keep a readable width, and
**Ctrl+K** opens search (**Ctrl+1** to **Ctrl+4** switch tabs).

## Building

Flutter 3.50 or later. From this folder:

```bash
flutter pub get
```

```bash
flutter test
```

**Android:** `flutter build apk` (or `flutter run` with a phone connected).

**iOS** (on a Mac): `flutter build ios`. For the home screen widget and
background checks, follow [ios/WIDGET_SETUP.md](ios/WIDGET_SETUP.md).

**Linux:** the sign-in browser uses WPE WebKit, so install it first:

```bash
sudo pacman -S wpewebkit
```

The sign-in plugin also insists on libwpe, which newer WPE WebKit no longer
needs and Arch no longer packages. Get it from the AUR:

```bash
yay -S libwpe-git
```

`linux/CMakeLists.txt` works around two problems in the plugin's beta: a
setting WebKit 2.54 renamed, and an install folder that would point at
`/usr/local`.

On Ubuntu or Debian, install the WPE WebKit development package
(`libwpewebkit-2.0-dev` or `libwpewebkit-1.1-dev`, depending on the release;
the build error names it if it's missing). Then:

```bash
flutter build linux --release
```

The app is in `build/linux/x64/release/bundle/` (run `./myhwu`). Saving an AI
API key needs a keyring (GNOME Keyring or KWallet) running.

**Windows** (on a Windows PC, with Visual Studio's "Desktop development with
C++"): `flutter build windows --release`. Sign-in uses Microsoft Edge
WebView2, which comes with Windows 10 and 11. The app is in
`build\windows\x64\runner\Release\`.

## More

- [AUDIT.md](AUDIT.md): security, privacy and quality review, fixed and open items.
- Community content (links, guides, announcements) lives in `assets/content/`
  and is also fetched from this repository, so it can be updated without a new
  release.
