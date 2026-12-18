# MyHWU (Unofficial)

A community-built portal for Heriot-Watt University students. It started as a
simple links website kept by student reps (`hw-cs-reps/portal`), went
unmaintained, and is being revived as a mobile app for Android and iOS, built
with Flutter. The old website is in this repo's git history.

This project is not affiliated with Heriot-Watt University or the Student Union.

## Repository layout

```
design/   Mockups, wireframes, the crest, and the design decisions.
myhwu/    The Flutter app (Android and iOS).
  assets/content/   Links, contacts, guides, announcements, campuses (JSON).
                    The app fetches these from GitHub, so a fix is a pull request.
  lib/core/         App state, theme, link helpers
  lib/data/         Content models and loader
  lib/services/     In-app sign-in services and the Canvas reader
  lib/features/     Screens
```

## Running the app

```
cd myhwu
flutter pub get
flutter run
```

## How sign-in works

Students sign in to Canvas, Timetable Explorer and Student Self Service on the
real university pages, inside an in-app browser on their phone. The app never
sees passwords and has no server: it reuses the browser's own login to read
data, the same way the website does. No university IT approval is needed.

## Contributing

Pull requests are welcome. Released under the BSD 2-Clause licence (see `LICENSE`).
