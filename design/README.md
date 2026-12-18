# Design

| File | What it is |
|---|---|
| `app-screens-mockup.png` | The original high-fidelity mockup of 11 app screens |
| `hwu-crest.svg` | Heriot-Watt crest used on the Welcome screen |
| [Wireframes canvas](https://claude.ai/artifact/CucV7qTBbMAZ3novPFhfpx) | 21 clickable low-fidelity wireframes (private to the owner until shared) |

## Key decisions

- **No IT-approved Microsoft app.** Students sign in to each official site (Canvas, Timetable Explorer, Student Self Service) in an in-app browser on their phone. The app reuses that login; nothing goes through a server and the app never reads the password.
- **Outlook and Teams** open the official Microsoft apps.
- **All campuses**: Edinburgh, Dubai, Malaysia, Orkney, Scottish Borders, online.
- **Community-maintained content** (links, announcements, guides) will live as data files in this repo, served by GitHub Pages, so fixes are pull requests, not app releases.
