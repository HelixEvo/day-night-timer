import CoreLocation
import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var sync: ScheduleSync
    @State private var original: TimerSettings
    @State private var draft: TimerSettings
    @State private var syncEnabled: Bool
    @State private var confirmReplace = false
    @StateObject private var locator = SunLocationLookup()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(settings: TimerSettings, syncEnabled: Bool) {
        _original = State(initialValue: settings)
        _draft = State(initialValue: settings)
        _syncEnabled = State(initialValue: syncEnabled)
    }

    private var canSave: Bool {
        switch draft.mode {
        case .fixed:
            return draft.dayStartMinutes != draft.nightStartMinutes
        case .sun:
            return draft.latitude != nil && draft.longitude != nil && locator.state != .working
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Timing", selection: $draft.mode) {
                        Text("Schedule").tag(TimerSettings.Mode.fixed)
                        Text("Sunrise & sunset").tag(TimerSettings.Mode.sun)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("When day and night begin")
                } footer: {
                    Text("The sand starts at the top when day begins and again when night begins. It runs until the next change.")
                }

                if draft.mode == .fixed {
                    scheduleSection
                } else {
                    locationSection
                }

                syncSection
                privacySection
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.052, green: 0.078, blue: 0.13))
            .navigationTitle("Day & night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if original != sync.settings && draft != sync.settings && draft != original {
                            confirmReplace = true
                        } else {
                            save()
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Color(red: 0.96, green: 0.76, blue: 0.48))
        .alert("The schedule changed while you were editing", isPresented: $confirmReplace) {
            Button("Use My Changes", role: .destructive) { save() }
            Button("Keep Updated Schedule", role: .cancel) { dismiss() }
        } message: {
            Text("Saving your changes will replace the schedule received from another device.")
        }
        .onChange(of: sync.settings) { _, updated in
            if draft == original && locator.state != .working {
                original = updated
                draft = updated
            }
        }
        .onChange(of: sync.enabled) { _, enabled in syncEnabled = enabled }
        .onChange(of: locator.coordinate) { _, point in
            if let point, draft.mode == .sun {
                draft.latitude = point.latitude
                draft.longitude = point.longitude
            }
        }
        .onChange(of: draft.mode) { _, mode in
            if mode == .fixed { locator.cancel() }
        }
        .onDisappear { locator.cancel() }
    }

    private func save() {
        sync.save(draft == original ? sync.settings : draft, sync: syncEnabled)
        dismiss()
    }

    private var syncSection: some View {
        Section {
            Toggle("Sync with iCloud", isOn: $syncEnabled)
            if syncEnabled && sync.enabled {
                HStack {
                    Button("Sync Now") { sync.syncNow() }
                        .disabled(sync.syncing || sync.conflict != nil || draft != original)
                    Spacer()
                    if sync.syncing { ProgressView() }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if syncEnabled {
                    Text("Sync your schedule and any saved approximate location across devices signed in to the same Apple Account.")
                }
                if syncEnabled != sync.enabled {
                    Text(syncEnabled ? "Tap Done to start syncing." : "Tap Done to stop syncing. Both your local and iCloud copies will be kept.")
                } else if !sync.status.isEmpty {
                    Text(sync.status)
                }
            }
        }
    }

    private var privacySection: some View {
        Section {
            if let policy = URL(string: "https://github.com/HelixEvo/day-night-timer/blob/main/PRIVACY.md") {
                Link("Privacy policy", destination: policy)
            }
            if let support = URL(string: "https://github.com/HelixEvo/day-night-timer/blob/main/SUPPORT.md") {
                Link("Get support", destination: support)
            }
            if draft.latitude != nil {
                Button("Clear saved location", role: .destructive) {
                    locator.cancel()
                    draft.latitude = nil
                    draft.longitude = nil
                    draft.mode = .fixed
                }
            }
        } header: {
            Text("Privacy and support")
        } footer: {
            if draft.latitude != nil {
                Text("Clearing the location switches to Schedule. Tap Done to save.")
            } else if original.latitude != nil {
                Text("Tap Done to clear the location for the app and widget, or Cancel to keep it.")
            }
        }
    }

    private var scheduleSection: some View {
        Section {
            DatePicker("Day begins", selection: clockTime($draft.dayStartMinutes), displayedComponents: .hourAndMinute)
            DatePicker("Night begins", selection: clockTime($draft.nightStartMinutes), displayedComponents: .hourAndMinute)
        } header: {
            Text("Local time")
        } footer: {
            if draft.dayStartMinutes == draft.nightStartMinutes {
                Text("Choose different times for day and night.").foregroundStyle(.orange)
            }
        }
        .environment(\.timeZone, .gmt)
    }

    // A fixed reference date and zone let either picker represent every wall-clock minute,
    // including minutes skipped by today's daylight-saving transition.
    private func clockTime(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Date(timeIntervalSinceReferenceDate: Double(minutes.wrappedValue * 60)) },
            set: { date in
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                minutes.wrappedValue = calendar.component(.hour, from: date) * 60
                    + calendar.component(.minute, from: date)
            }
        )
    }

    private var locationSection: some View {
        Section {
            if let latitude = draft.latitude, let longitude = draft.longitude {
                LabeledContent("Saved location") {
                    Text(String(format: "%.1f° %@, %.1f° %@", abs(latitude), latitude < 0 ? "S" : "N",
                                abs(longitude), longitude < 0 ? "W" : "E"))
                        .monospacedDigit()
                }
            }
            Button(action: locator.request) {
                HStack {
                    Label(draft.latitude == nil ? "Use current location" : "Update location",
                          systemImage: "location")
                    if locator.state == .working {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(locator.state == .working)

            if let message = locator.state.message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if locator.state == .denied {
                Button("Open app settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("Sun location")
        } footer: {
            Text("Sunrise and sunset are calculated on your device. Only an approximate location is saved. Update it when you travel.")
        }
    }
}

private final class SunLocationLookup: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Point: Equatable {
        let latitude: Double
        let longitude: Double
    }

    enum State: Equatable {
        case idle, working, denied, restricted, unavailable

        var message: String? {
            switch self {
            case .denied: return "Location access is off. Enable it in Settings or choose Schedule."
            case .restricted: return "This device restricts location access. You can choose Schedule instead."
            case .unavailable: return "Couldn’t get a location. Try again or choose Schedule."
            case .idle, .working: return nil
            }
        }
    }

    @Published private(set) var coordinate: Point?
    @Published private(set) var state = State.idle
    private var manager: CLLocationManager?
    private var requestedFix = false

    func request() {
        cancel()
        coordinate = nil
        state = .working
        let manager = CLLocationManager()
        self.manager = manager
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            handleAuthorization(manager)
        }
    }

    func cancel() {
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        requestedFix = false
        state = .idle
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager, state == .working else { return }
        handleAuthorization(manager)
    }

    private func handleAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if !requestedFix {
                requestedFix = true
                manager.requestLocation()
            }
        case .denied: finish(with: .denied)
        case .restricted: finish(with: .restricted)
        case .notDetermined: break
        @unknown default: finish(with: .unavailable)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard manager === self.manager else { return }
        guard let fix = locations.last(where: {
            $0.horizontalAccuracy >= 0 && CLLocationCoordinate2DIsValid($0.coordinate)
                && abs($0.timestamp.timeIntervalSinceNow) < 600
        }) else {
            finish(with: .unavailable)
            return
        }
        coordinate = Point(latitude: (fix.coordinate.latitude * 10).rounded() / 10,
                           longitude: (fix.coordinate.longitude * 10).rounded() / 10)
        finish(with: .idle)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard manager === self.manager else { return }
        finish(with: (error as? CLError)?.code == .denied ? .denied : .unavailable)
    }

    private func finish(with state: State) {
        cancel()
        self.state = state
    }
}
