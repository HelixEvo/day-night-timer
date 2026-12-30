# Day & Night Timer

Day & Night Timer is a native SwiftUI app for iPad and iPhone running iOS or iPadOS 17 or later. The hourglass starts with all the sand at the top each time day or night begins. With a 07:00–19:00 schedule, the daytime glass is halfway through at 13:00. The night starts at 19:00 and runs through to 07:00 the next morning. The timer uses the actual duration between transitions, including when the clocks change.

## Run on an iPad simulator

1. Open `DayNightTimer.xcodeproj` in Xcode 16 or later.
2. Select the **DayNightTimer** scheme and an **iPad Simulator** destination. Press **⌘R**.
3. In the app, open the sliders button to set when daytime and nighttime begin. The initial schedule uses 07:00 and 19:00 local time. Alternatively, select **Sunrise & sunset**, tap **Use current location**, then **Done**. The app calculates sun times on-device from the saved approximate location. Update the location after travelling.
4. On the simulator or iPad Home Screen, touch and hold an empty area, choose **Edit → Add Widget** (or **+** on earlier releases), search for **Day & Night Timer**, then choose **Simple Hourglass** for a visual-only face or **Day & Night Timer** for the detailed layout. Both offer small and medium sizes. Launch the app once first.

For a quick visual comparison in Xcode, open `DayNightTimer/ContentView.swift` and show the Canvas. The two previews display midday and night.

## Run on a physical iPad

1. Select the blue **DayNightTimer** project, then **DayNightTimer** under **PROJECT**. In **Build Settings**, find `DAY_NIGHT_TIMER_BUNDLE_ID`. It defaults to `com.helixevo.daynighttimer`. If your team cannot register that ID, choose a unique value for both Debug and Release before your first upload. The widget ID and App Group derive from this setting.
2. Under **TARGETS**, open **Signing & Capabilities** for **DayNightTimer** and **DayNightTimerWidget**. Select the same development team on both targets and enable automatic signing.
3. Confirm both targets have access to the same App Group (`group.com.helixevo.daynighttimer` by default). If the group needs registering, register it with your development team and assign it to both App IDs. The App Group shares the schedule with the widgets.
4. On the **DayNightTimer** app target, open **Signing & Capabilities → iCloud**. Confirm **CloudKit** and **Key-value storage** are enabled. Select the existing `iCloud.com.helixevo.daynighttimer` container (or `iCloud.<app bundle ID>` for a customised ID). If missing, check the team and refresh the container list. Use **+** only if the exact container is still absent. Keep the widget on App Groups only.
5. Select the paired iPad as the run destination and press **⌘R**.

## Optional iCloud sync

Turn on **Sync with iCloud** in the sliders sheet and tap **Done** on each device using the same Apple Account. The local App Group remains the source for both widgets. The app reads one private CloudKit record (`DayNightSchedule`, ID `schedule-v1`) with an encrypted Bytes field named `settings`. Only a random change signal goes through iCloud key-value storage. The app checks on activation, after edits, on a change signal and on **Sync Now**.

The first device seeds an empty account. A fresh install restores the existing schedule after opt-in. Different customised schedules and concurrent edits prompt for a choice. The app keeps edits locally while offline after initial setup and retries automatically. Widgets refresh when the app applies a new schedule.

### iCloud release checklist

The app creates the private `schedule-v1` record on first sync. No query indexes or manually created records are needed.

| Record type | Field | CloudKit type |
| --- | --- | --- |
| `DayNightSchedule` | `settings` | Encrypted Bytes |

1. **Before TestFlight**, open [CloudKit Console](https://icloud.developer.apple.com/) and select this app’s container. Check **Production → Schema → Record Types** against the table, including field types. TestFlight and the App Store both use Production. If it matches, go straight to the device checks.
2. **If a type or field is missing**, use a build connected to Development. On a signed-in device, enable sync, edit a schedule and tap **Done**. Check **Development → Schema → Record Types**. You can also add missing types and fields there using the table. If an existing Production field has the wrong type, plan a compatible migration before deploying.
3. **Review the changes** under **Deploy Schema Changes** in Development. With release approval, [deploy the schema](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema) and repeat the Production check. Development records stay in Development. Ordinary edits to data inside `settings` need no schema deployment.

**Device checks**

Use two iPads on the same Apple Account and in the same environment. Run these checks in Development and again in TestFlight before App Store submission.

- Enable sync on one device and wait for success before enabling the other.
- Change a time on the first iPad, tap **Done** and confirm the other receives the change. Repeat in reverse. Check **Sync Now** reports **Up to date**. Also check conflicting edits and clearing the saved location.
- Edit while offline, reconnect and confirm the change arrives. Turn off sync and check the local copy remains available.

## App and widget behaviour

- The app draws a live falling sand stream. The amount of sand in either chamber is based on local time, so closing and reopening the app catches up immediately.
- The sky, sand, countdown and progress indicators follow the same schedule. **Sunrise & sunset** uses the previous and next solar events at the saved location. Reduce Motion shows a still stream with the current fill level.
- **Simple Hourglass** shows the glass, the day or night sky and a clockwise ring around the glass. The ring fills with the lower chamber. In tinted modes a sun or moon indicates the phase. VoiceOver reads the phase and its elapsed percentage.
- The detailed **Day & Night Timer** widget shows the percentage of the current day or night elapsed in the small size and a countdown to its end in the medium size. Both sizes show the end time. Both widget styles schedule sand snapshots about every five minutes and at each change of day or night. iPadOS controls when it displays them.
- No third-party packages, server or API keys are required.

## First App Store release

1. Enrol in the [Apple Developer Program](https://developer.apple.com/programs/) and configure the bundle identifier, team and App Group as described above. Keep the chosen app identifier for later releases.
2. In [App Store Connect](https://appstoreconnect.apple.com/apps), choose **Apps → + → New App**. Select **iOS** for this iPhone and iPad app, enter **Day & Night Timer** as the name, choose a primary language and internal SKU, and select the bundle identifier for the **DayNightTimer** app target. The widget ships inside the app.
3. After promotion to `main`, open the [privacy policy](https://github.com/HelixEvo/day-night-timer/blob/main/PRIVACY.md) and [support page](https://github.com/HelixEvo/day-night-timer/blob/main/SUPPORT.md) while signed out. Check both links in the app under **Privacy and support**. Use the same URLs for **Privacy Policy URL** and **Support URL** in App Store Connect. Review the optional iCloud behaviour when completing the [App Privacy questionnaire](https://developer.apple.com/app-store/app-privacy-details/) for the shipping build.
4. Test the release candidate on an iPad. Check each sky using the **Schedule** setting, then check both sizes of the Home Screen widget. For submission, build with Xcode 26 or later and the iOS/iPadOS 26 SDK or later. The minimum supported device OS can stay at 17. Check [Apple’s submission requirements](https://developer.apple.com/support/upcoming-requirements/) before a later release.
5. In Xcode select the **DayNightTimer** scheme and **Any iOS Device (arm64)** or a connected iPad. Choose **Product → Archive**. In **Window → Organizer → Archives**, select that archive, choose **Distribute App → TestFlight & App Store** and follow the upload prompts. Once processing finishes, you can install the build on your iPad through TestFlight.
6. In the App Store version record, select the processed build. Add the description, category, age-rating answers, review contact, support URL, price, availability, and [screenshots for the supported iPad and iPhone displays](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). Day and night make a useful screenshot pair.
7. Choose manual release if you want to control the launch. Select **Add for Review**, then **Submit for Review**. After approval, release the version from App Store Connect if you chose manual release.

## App Store screenshots

In GitHub, open **Actions → App Store screenshots → Run workflow**. Select the branch you want to capture and choose **Run workflow**. Once the run finishes, download **Day-Night-Timer-App-Store** from **Artifacts** within seven days. The archive contains a folder for each device size.

Screenshots run only on request. Pushes, pull requests, merges and releases do not start a capture.
