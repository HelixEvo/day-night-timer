import Foundation

struct DayPhase {
    let isDay: Bool
    let start: Date?
    let end: Date?

    // Use elapsed seconds between local transitions, including short and long BST nights.
    func progress(at date: Date) -> Double {
        guard let start, let end, start < end else { return 0 }
        let fraction = date.timeIntervalSince(start) / end.timeIntervalSince(start)
        return min(1, max(0, fraction))
    }
}

enum DayCycle {
    static func phase(at date: Date, settings: TimerSettings, calendar: Calendar = .current) -> DayPhase {
        if settings.mode == .sun,
           let latitude = settings.latitude, (-90...90).contains(latitude),
           let longitude = settings.longitude, (-180...180).contains(longitude) {
            return SolarHorizon(latitude: latitude, longitude: longitude).phase(at: date)
        }

        return clockPhase(at: date, settings: settings, calendar: calendar)
    }

    private static func clockPhase(at date: Date, settings: TimerSettings, calendar: Calendar) -> DayPhase {
        let boundaries = [(settings.dayStartMinutes, true), (settings.nightStartMinutes, false)]
            .sorted { $0.0 < $1.0 }
        var changes: [(time: Date, isDay: Bool)] = []
        let today = calendar.startOfDay(for: date)

        // Resolve each boundary separately in local time. On the spring clock change,
        // two skipped wall times can resolve to the same instant; the later setting wins.
        for offset in -2...2 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            for (minutes, isDay) in boundaries {
                guard let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60,
                                               second: 0, of: day, matchingPolicy: .nextTime,
                                               repeatedTimePolicy: .first, direction: .forward) else { continue }
                if changes.last?.time == time { changes.removeLast() }
                if changes.last?.isDay != isDay { changes.append((time, isDay)) }
            }
        }

        let current = changes.last { $0.time <= date }
        let next = changes.first { $0.time > date }
        return DayPhase(isDay: current?.isDay ?? false, start: current?.time, end: next?.time)
    }
}

private struct SolarHorizon {
    private static let radians = Double.pi / 180
    private static let horizon = sin(-0.833 * radians)
    private static let halfDay = 43_200.0
    private let latitudeSin: Double
    private let latitudeCos: Double
    private let longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitudeSin = sin(latitude * Self.radians)
        self.latitudeCos = cos(latitude * Self.radians)
        self.longitude = longitude
    }

    func phase(at date: Date) -> DayPhase {
        let second = floor(date.timeIntervalSince1970)
        let isDay = height(at: second) >= 0
        return DayPhase(isDay: isDay,
                        start: boundary(from: second, isDay: isDay, direction: -1),
                        end: boundary(from: second, isDay: isDay, direction: 1))
    }

    // US Naval Observatory solar coordinates (https://aa.usno.navy.mil/faq/sun_approx).
    // The signed value is sin(solar altitude) minus the conventional sunrise horizon.
    private func height(at second: Double) -> Double {
        let days = second / 86_400 - 10_957.5  // UTC days since 2000-01-01 12:00
        let anomaly = (357.529 + 0.98560028 * days) * Self.radians
        let meanLongitude = (280.459 + 0.98564736 * days) * Self.radians
        let sunLongitude = meanLongitude + (1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * Self.radians
        let obliquity = (23.439 - 0.00000036 * days) * Self.radians
        let declinationSin = sin(obliquity) * sin(sunLongitude)
        let declinationCos = sqrt(1 - declinationSin * declinationSin)
        let rightAscension = atan2(cos(obliquity) * sin(sunLongitude), cos(sunLongitude))
        let utcFraction = (second / 86_400).truncatingRemainder(dividingBy: 1)
        let hourAngle = (utcFraction - 0.5) * 2 * Double.pi + longitude * Self.radians
            + meanLongitude - rightAscension
        return latitudeSin * declinationSin + latitudeCos * declinationCos * cos(hourAngle) - Self.horizon
    }

    private func boundary(from second: Double, isDay: Bool, direction: Int) -> Date? {
        let longitudeOffset = longitude * 240  // Four minutes per degree east of Greenwich.
        let halfDayIndex = Int(floor((second + longitudeOffset) / Self.halfDay))
        var previous = second

        // Search for the surrounding sunrise and sunset, even across a polar season.
        // The starting offset admits extrema near the current time in either direction.
        for offset in -1...735 {
            let index = halfDayIndex + offset * direction
            let meanTransit = Double(index) * Self.halfDay - longitudeOffset
            let sample = extremum(near: meanTransit, isNoon: !index.isMultiple(of: 2)).rounded()
            guard (sample - previous) * Double(direction) > 0 else { continue }
            if (height(at: sample) >= 0) != isDay {
                return crossing(between: min(previous, sample), and: max(previous, sample))
            }
            previous = sample
        }
        return nil
    }

    private func extremum(near meanTransit: Double, isNoon: Bool) -> Double {
        // Near the polar circles a short interval of daylight or darkness can fall
        // between samples. Locate the local extremum when it is close to the horizon.
        guard abs(height(at: meanTransit)) < 0.01 else { return meanTransit }
        var lower = meanTransit - Self.halfDay / 2
        var upper = meanTransit + Self.halfDay / 2
        for _ in 0..<26 {
            let third = (upper - lower) / 3
            let left = lower + third
            let right = upper - third
            if (height(at: left) < height(at: right)) == isNoon {
                lower = left
            } else {
                upper = right
            }
        }
        return (lower + upper) / 2
    }

    private func crossing(between earlier: Double, and later: Double) -> Date {
        let wasDay = height(at: earlier) >= 0
        var lower = earlier
        var upper = later
        while upper - lower > 1 {
            let midpoint = floor((lower + upper) / 2)
            if (height(at: midpoint) >= 0) == wasDay {
                lower = midpoint
            } else {
                upper = midpoint
            }
        }
        // Return the first whole second of the new phase, including when a widget
        // asks for the phase at exactly this transition.
        return Date(timeIntervalSince1970: upper)
    }
}
