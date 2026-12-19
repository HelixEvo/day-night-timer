import SwiftUI

@main
struct DayNightTimerApp: App {
    @StateObject private var schedule = ScheduleSync()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView(settings: schedule.settings)
                .environmentObject(schedule)
        }
        .onChange(of: phase, initial: true) { _, phase in
            schedule.setActive(phase == .active)
        }
    }
}
