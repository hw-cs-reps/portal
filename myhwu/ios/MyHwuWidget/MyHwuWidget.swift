// MyHWU home screen widget for iOS: next class and next Canvas deadline.
// Add this file to a Widget Extension target named "MyHwuWidget" in Xcode;
// see ios/WIDGET_SETUP.md. The app writes the data (lib/services/widget_data.dart).

import SwiftUI
import WidgetKit

private let appGroup = "group.io.adamalnajar.myhwuremastered"

struct Item: Decodable {
  let kind: String
  let title: String
  let detail: String
  let start: Double  // ms since 1970
  let end: Double
  var startDate: Date { Date(timeIntervalSince1970: start / 1000) }
  var endDate: Date { Date(timeIntervalSince1970: end / 1000) }
}

struct Entry: TimelineEntry {
  let date: Date
  let nextClass: Item?
  let nextDue: Item?
}

private func loadItems() -> [Item] {
  guard let json = UserDefaults(suiteName: appGroup)?.string(forKey: "entries"),
        let data = json.data(using: .utf8),
        let items = try? JSONDecoder().decode([Item].self, from: data)
  else { return [] }
  return items
}

private func entry(at date: Date, from items: [Item]) -> Entry {
  let live = items.filter { $0.endDate > date }
  return Entry(
    date: date,
    nextClass: live.first { $0.kind == "class" },
    nextDue: live.first { $0.kind == "due" }
  )
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { Entry(date: Date(), nextClass: nil, nextDue: nil) }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(entry(at: Date(), from: loadItems()))
  }

  // One entry now and one each time a class starts or ends, so the widget
  // moves on by itself.
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let items = loadItems()
    let now = Date()
    var times = Set([now])
    for i in items where i.endDate > now {
      if i.startDate > now { times.insert(i.startDate) }
      times.insert(i.endDate)
    }
    let entries = times.sorted().prefix(40).map { entry(at: $0, from: items) }
    completion(Timeline(entries: Array(entries), policy: .after(now.addingTimeInterval(6 * 3600))))
  }
}

struct MyHwuWidgetView: View {
  let entry: Entry

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("NEXT CLASS").font(.caption2.bold()).foregroundStyle(.white.opacity(0.8))
      if let c = entry.nextClass {
        Text(c.title).font(.headline).foregroundStyle(.white).lineLimit(1)
        Group {
          if c.startDate <= entry.date { Text("Now · \(c.detail)") }
          else { Text(c.startDate, style: .relative) + Text(" · \(c.detail)") }
        }
        .font(.caption).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
      } else {
        Text("No upcoming classes").font(.headline).foregroundStyle(.white)
      }
      if let d = entry.nextDue {
        Spacer(minLength: 6)
        Text("NEXT DEADLINE").font(.caption2.bold()).foregroundStyle(.white.opacity(0.8))
        Text(d.title).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
        Text(d.detail).font(.caption2).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .containerBackground(Color(red: 0x16 / 255, green: 0x3B / 255, blue: 0x6D / 255), for: .widget)
  }
}

@main
struct MyHwuWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "MyHwuWidget", provider: Provider()) { MyHwuWidgetView(entry: $0) }
      .configurationDisplayName("MyHWU")
      .description("Your next class and next Canvas deadline.")
      .supportedFamilies([.systemSmall, .systemMedium])
  }
}
