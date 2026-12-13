import SwiftUI
import WidgetKit

private struct HourglassEntry: TimelineEntry {
    let date: Date
    let phase: DayPhase

    var progress: Double { phase.progress(at: date) }
}

private struct HourglassTimeline: TimelineProvider {
    func placeholder(in context: Context) -> HourglassEntry {
        let now = Date.now
        let calendar = Calendar.current
        let phase = DayCycle.phase(at: now, settings: TimerSettings.load(), calendar: calendar)
        return HourglassEntry(date: now, phase: phase)
    }

    func getSnapshot(in context: Context, completion: @escaping (HourglassEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HourglassEntry>) -> Void) {
        let now = Date.now
        let settings = TimerSettings.load()
        let calendar = Calendar.current
        let horizon = now.addingTimeInterval(12 * 3600)
        let sampleInterval: TimeInterval = 5 * 60
        var cursor = now
        var entries: [HourglassEntry] = []

        var phase = DayCycle.phase(at: now, settings: settings, calendar: calendar)
        while cursor <= horizon {
            if let transition = phase.end, transition <= cursor {
                phase = DayCycle.phase(at: cursor, settings: settings, calendar: calendar)
            }
            entries.append(HourglassEntry(date: cursor, phase: phase))

            // Give each day/night change its own snapshot, even between normal samples.
            let nextSample = cursor.addingTimeInterval(sampleInterval)
            if let end = phase.end, end > cursor, end.timeIntervalSince(nextSample) < sampleInterval {
                cursor = end
            } else {
                cursor = nextSample
            }
        }

        // Keep six hours of entries in reserve if iPadOS delays the next timeline.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3600))))
    }
}

private struct HourglassWidgetView: View {
    enum Layout { case detailed, simple }

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let entry: HourglassEntry
    let layout: Layout

    private var showsSky: Bool {
        renderingMode == .fullColor && showsBackground
    }

    private var ink: Color {
        guard showsSky else { return .primary }
        return entry.phase.isDay ? Color(red: 0.03, green: 0.10, blue: 0.19) : .white
    }

    private var secondaryInk: Color {
        guard showsSky else { return .secondary }
        return entry.phase.isDay
            ? Color(red: 0.07, green: 0.18, blue: 0.28)
            : Color(red: 0.82, green: 0.87, blue: 0.96)
    }

    private var accent: Color {
        guard showsSky else { return .primary }
        return entry.phase.isDay
            ? Color(red: 0.07, green: 0.20, blue: 0.33)
            : Color(red: 0.79, green: 0.88, blue: 1.00)
    }

    var body: some View {
        Group {
            switch layout {
            case .simple:
                simpleFace
            case .detailed:
                if family == .systemSmall {
                    small
                } else {
                    medium
                }
            }
        }
        .foregroundStyle(ink)
        .containerBackground(for: .widget) {
            if showsSky {
                PhaseSky(isDay: entry.phase.isDay, placement: .widget)
            }
        }
    }

    private var simpleFace: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let shortSide = min(size.width, size.height)
            let compact = family == .systemSmall
            let diameter = shortSide * (compact ? 0.78 : 0.86)
            let lineWidth = max(3, diameter * 0.037)

            ZStack {
                Circle()
                    .strokeBorder(ink.opacity(0.24), lineWidth: lineWidth)
                if entry.progress > 0 {
                    Circle()
                        .inset(by: lineWidth / 2)
                        .trim(from: 0, to: CGFloat(entry.progress))
                        .stroke(accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
                glass.frame(width: diameter * 0.62, height: diameter * 0.86)
            }
            .frame(width: diameter, height: diameter)
            // In a square, leave the upper trailing corner clear for the sun or moon.
            .position(x: size.width * (compact ? 0.44 : 0.50),
                      y: size.height * (compact ? 0.55 : 0.50))

            if !showsSky {
                Image(systemName: entry.phase.isDay ? "sun.max.fill" : "moon.stars.fill")
                    .font(.system(size: shortSide * 0.16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .widgetAccentable()
                    .position(x: size.width * 0.82, y: size.height * 0.21)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.phase.isDay ? "Daytime" : "Nighttime")
        .accessibilityValue(Text("\(entry.progress, format: .percent.precision(.fractionLength(0)).rounded(rule: .down)) elapsed"))
        .accessibilityAddTraits(.isImage)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 3) {
            phaseLabel
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.progress, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                        .font(.system(size: 29, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Text(entry.phase.isDay ? "of day elapsed" : "of night elapsed")
                        .font(.caption2)
                        .foregroundStyle(secondaryInk)
                }
                .minimumScaleFactor(0.75)
                .accessibilityElement(children: .combine)
                glass
                    .padding(.top, showsSky ? 12 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            nextTransition
                .font(.caption2.weight(.medium))
                .foregroundStyle(accent)
        }
    }

    private var medium: some View {
        GeometryReader { geometry in
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    phaseLabel
                    Spacer(minLength: 3)
                    if let start = entry.phase.start, let end = entry.phase.end, start < end {
                        Text(timerInterval: start...end, countsDown: true)
                            .font(.system(size: 32, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                        Text(entry.phase.isDay ? "until night" : "until day")
                            .font(.caption)
                            .foregroundStyle(secondaryInk)
                    }
                    Spacer(minLength: 4)
                    nextTransition
                        .font(.caption.weight(.medium))
                        .foregroundStyle(accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                glass
                    .padding(.top, showsSky ? geometry.size.height * 0.28 : 0)
                    .frame(width: geometry.size.width * 0.35)
            }
        }
    }

    private var phaseLabel: some View {
        Label {
            Text(entry.phase.isDay ? "Daytime" : "Nighttime")
                .font(.headline)
        } icon: {
            Image(systemName: entry.phase.isDay ? "sun.max.fill" : "moon.stars.fill")
                .font(.subheadline)
                .foregroundStyle(accent)
                .widgetAccentable()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var glass: some View {
        HourglassView(progress: entry.progress, isDay: entry.phase.isDay, animated: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    private var nextTransition: some View {
        Group {
            if let end = entry.phase.end {
                if end.timeIntervalSince(entry.date) > 24 * 3600 {
                    if entry.phase.isDay {
                        Text("Day ends \(end, format: .dateTime.day().month(.abbreviated))")
                    } else {
                        Text("Night ends \(end, format: .dateTime.day().month(.abbreviated))")
                    }
                } else if entry.phase.isDay {
                    Text("Day ends at \(end, style: .time)")
                } else {
                    Text("Night ends at \(end, style: .time)")
                }
            } else {
                Text(entry.phase.isDay ? "Daylight continues" : "Night continues")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

@main
struct DayNightTimerWidgets: WidgetBundle {
    var body: some Widget {
        DayNightTimerWidget()
        SimpleHourglassWidget()
    }
}

struct DayNightTimerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayNightTimerWidget", provider: HourglassTimeline()) { entry in
            HourglassWidgetView(entry: entry, layout: .detailed)
        }
        .configurationDisplayName("Day & Night Timer")
        .description("See how much of the current day or night has passed and when it ends.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct SimpleHourglassWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayNightTimerSimpleHourglass", provider: HourglassTimeline()) { entry in
            HourglassWidgetView(entry: entry, layout: .simple)
        }
        .configurationDisplayName("Simple Hourglass")
        .description("The ring and sand start again when day or night begins.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}
