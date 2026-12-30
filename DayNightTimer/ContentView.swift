import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var sync: ScheduleSync
    let settings: TimerSettings
    @State private var showSettings = false
    @State private var phaseCache = PhaseCache()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            // The first second of a new period shows an empty lower chamber.
            let date = Date(timeIntervalSinceReferenceDate: floor(tick.date.timeIntervalSinceReferenceDate))
            let calendar = Calendar.current
            let phase = phaseCache.phase(at: date, settings: settings, calendar: calendar)
            DayDisplay(date: date, phase: phase,
                       usesSun: settings.mode == .sun && settings.latitude != nil && settings.longitude != nil,
                       animateGlass: scenePhase == .active && !showSettings,
                       openSettings: { showSettings = true })
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings, syncEnabled: sync.enabled)
        }
        .alert("Which schedule should all devices use?", isPresented: Binding(
            get: { !showSettings && sync.conflict != nil },
            set: { _ in }
        ), presenting: sync.conflict) { choice in
            Button("Use iCloud Schedule") { sync.resolve(choice, useCloud: true) }
            Button("Use This Device’s Schedule") { sync.resolve(choice, useCloud: false) }
            Button("Turn Off Sync", role: .cancel) { sync.disable() }
        } message: { choice in
            Text("This device uses \(settings.summary). iCloud has \(choice.remote.summary). Turning off sync keeps the two schedules separate.")
        }
        .alert("iCloud sync is off", isPresented: Binding(
            get: { !showSettings && sync.stoppedReason != nil },
            set: { if !$0 { sync.stoppedReason = nil } }
        ), presenting: sync.stoppedReason) { _ in
            Button("OK") {}
        } message: { reason in
            Text(reason)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                phaseCache = PhaseCache()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            phaseCache = PhaseCache()
        }
    }
}

private extension TimerSettings {
    var summary: String {
        let hours = String(format: "%02d:%02d–%02d:%02d", dayStartMinutes / 60, dayStartMinutes % 60,
                           nightStartMinutes / 60, nightStartMinutes % 60)
        guard let latitude, let longitude else { return "\(hours) with no saved location" }
        let place = String(format: "%.1f°, %.1f°", latitude, longitude)
        return mode == .sun ? "sunrise and sunset at \(place) (schedule \(hours))"
                            : "\(hours) with \(place) saved"
    }
}

// A solar phase can last months near a pole. Keep astronomical work off the animation clock.
private final class PhaseCache {
    private var last: (at: Date, settings: TimerSettings, zone: TimeZone, phase: DayPhase)?

    func phase(at date: Date, settings: TimerSettings, calendar: Calendar) -> DayPhase {
        if let last, last.settings == settings, last.zone == calendar.timeZone,
           date >= last.at, date.timeIntervalSince(last.at) < 3600,
           last.phase.end.map({ date < $0 }) ?? true {
            return last.phase
        }
        let current = DayCycle.phase(at: date, settings: settings, calendar: calendar)
        last = (date, settings, calendar.timeZone, current)
        return current
    }
}

private struct DayDisplay: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let date: Date
    let phase: DayPhase
    let usesSun: Bool
    let animateGlass: Bool
    let openSettings: () -> Void

    private var progress: Double { phase.progress(at: date) }

    private var ink: Color {
        phase.isDay ? Color(red: 0.04, green: 0.12, blue: 0.21) : .white
    }

    private var tint: Color {
        phase.isDay ? Color(red: 0.09, green: 0.23, blue: 0.31) : Color(red: 0.69, green: 0.85, blue: 1.0)
    }

    private var secondaryInk: Color { ink.opacity(phase.isDay ? 0.85 : 0.76) }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 740 && proxy.size.width > proxy.size.height * 1.08 && !typeSize.isAccessibilitySize
            let inset: CGFloat = proxy.size.width >= 680 ? 38 : 20
            let contentWidth = min(1160, max(1, proxy.size.width - 2 * inset))
            let instrumentSize = wide
                ? min(contentWidth * 0.50, max(230, proxy.size.height - 150))
                : min(contentWidth, min(480, max(185, proxy.size.height * 0.44)))

            ZStack {
                PhaseSky(isDay: phase.isDay, placement: wide ? .wide : .portrait)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        Spacer(minLength: wide ? 22 : 8)
                        if wide {
                            HStack(spacing: max(30, contentWidth * 0.045)) {
                                instrument(size: instrumentSize)
                                readout(wide: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            VStack(spacing: 12) {
                                instrument(size: instrumentSize)
                                readout(wide: false)
                                    .frame(maxWidth: 540, alignment: .leading)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        Spacer(minLength: 22)
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 1160 + 2 * inset)
                    .frame(minHeight: proxy.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(ink)
        .preferredColorScheme(phase.isDay ? .light : .dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "hourglass")
                .font(.title3.weight(.medium))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text("Day & Night Timer")
                .font(.system(.title2, design: .serif, weight: .medium))
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(ink)
                    .background(.white.opacity(phase.isDay ? 0.38 : 0.07), in: Circle())
                    .overlay { Circle().strokeBorder(ink.opacity(0.16), lineWidth: 1) }
            }
            .accessibilityLabel("Day & Night Timer settings")
        }
    }

    private func instrument(size: CGFloat) -> some View {
        ZStack {
            Dial(progress: progress, tint: tint, ink: ink)
            HourglassView(progress: progress, isDay: phase.isDay, animated: animateGlass)
                .frame(width: size * 0.64, height: size * 0.82)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func readout(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: wide ? 22 : 13) {
            VStack(alignment: .leading, spacing: 6) {
                Label(phase.isDay ? "Daytime" : "Nighttime",
                      systemImage: phase.isDay ? "sun.max.fill" : "moon.stars.fill")
                    .foregroundStyle(ink)
                    .font(.headline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.white.opacity(phase.isDay ? 0.44 : 0.10), in: Capsule())
                Text(date, format: .dateTime.hour().minute())
                    .font(.system(size: wide ? 80 : 64, weight: .regular, design: .serif))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityLabel(Text("Local time, \(date, style: .time)"))
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.title3)
                    .foregroundStyle(secondaryInk)
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(phase.isDay ? "Day elapsed" : "Night elapsed").font(.headline)
                    Spacer(minLength: 8)
                    Text(progress, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .foregroundStyle(tint)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                GeometryReader { track in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ink.opacity(0.14))
                        Capsule().fill(LinearGradient(colors: [tint.opacity(0.56), tint],
                                                      startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(0, track.size.width * CGFloat(progress)))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        remaining
                        Spacer(minLength: 4)
                        transition
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 12) {
                        remaining
                        transition
                    }
                }
            }
            .padding(wide ? 22 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [.white.opacity(phase.isDay ? 0.58 : 0.10),
                                        .white.opacity(phase.isDay ? 0.32 : 0.035)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(phase.isDay ? 0.65 : 0.15), lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private var remaining: some View {
        if let end = phase.end {
            let seconds = max(0, end.timeIntervalSince(date))
            let minutes = Int(ceil(seconds / 60))
            VStack(alignment: .leading, spacing: 4) {
                Text(phase.isDay ? "Until night" : "Until day")
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                Group {
                    if seconds < 60 {
                        Text("<1m")
                    } else if minutes < 60 {
                        Text("\(minutes)m")
                    } else {
                        Text("\(minutes / 60)h \(minutes % 60)m")
                    }
                }
                .font(.headline)
                .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var transition: some View {
        let label = usesSun
            ? (phase.isDay ? "Sunset" : "Sunrise")
            : (phase.isDay ? "Day ends" : "Night ends")
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(secondaryInk)
            if let end = phase.end {
                if end.timeIntervalSince(date) > 86400 {
                    Text(end, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .font(.headline)
                } else {
                    Text(end, style: .time).font(.headline).monospacedDigit()
                }
            } else {
                Text("No change today").font(.headline)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Dial: View {
    let progress: Double
    let tint: Color
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = side * 0.475
            func point(_ fraction: Double, at radius: CGFloat) -> CGPoint {
                let radians = fraction * 2 * Double.pi - Double.pi / 2
                return CGPoint(x: centre.x + CGFloat(cos(radians)) * radius,
                               y: centre.y + CGFloat(sin(radians)) * radius)
            }
            let bounds = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
            context.stroke(Path(ellipseIn: bounds), with: .color(ink.opacity(0.19)), lineWidth: 1)
            for hour in 0..<48 {
                let major = hour % 6 == 0
                let fraction = Double(hour) / 48
                var mark = Path()
                mark.move(to: point(fraction, at: radius - 4))
                mark.addLine(to: point(fraction, at: radius - (major ? 13 : 7)))
                context.stroke(mark, with: .color(ink.opacity(major ? 0.50 : 0.24)), lineWidth: 1)
            }
            var arc = Path()
            arc.addArc(center: centre, radius: radius, startAngle: .degrees(-90),
                       endAngle: .degrees(-90 + progress * 360), clockwise: false)
            context.stroke(arc, with: .color(tint.opacity(0.66)), lineWidth: 1.5)
            let tip = point(progress, at: radius)
            for (r, opacity) in [(CGFloat(8), 0.12), (CGFloat(3.6), 1.0)] {
                let dot = CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: dot), with: .color(tint.opacity(opacity)))
            }
        }
    }
}

#if DEBUG
struct DayDisplay_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            example(hour: 12).previewDisplayName("Midday")
            example(hour: 21).previewDisplayName("Night")
        }
        .previewInterfaceOrientation(.landscapeLeft)
    }

    private static func example(hour: Int) -> some View {
        let calendar = Calendar.current
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return DayDisplay(date: date,
                          phase: DayCycle.phase(at: date, settings: TimerSettings(), calendar: calendar),
                          usesSun: false, animateGlass: false, openSettings: {})
    }
}
#endif
