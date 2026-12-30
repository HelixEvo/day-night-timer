"""Capture native App Store images on a Mac with Xcode and an iOS Simulator runtime."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build" / "AppStoreScreenshots"
BUNDLE = "com.helixevo.daynighttimer"
DEVICES = {
    "iPhone": (["iPhone 16 Pro", "iPhone 17 Pro", "iPhone 17", "iPhone 16", "iPhone 15 Pro"],
               {(1206, 2622), (1179, 2556)}),
    "iPhone-Large": (["iPhone 16 Pro Max", "iPhone 17 Pro Max", "iPhone 16 Plus",
                      "iPhone 15 Pro Max", "iPhone 15 Plus"],
                     {(1320, 2868), (1290, 2796)}),
    "iPad": (["iPad Pro 13-inch (M4)", "iPad Pro 13-inch (M5)", "iPad Air 13-inch (M3)",
              "iPad Air 13-inch (M2)", "iPad Pro (12.9-inch) (6th generation)"],
             {(2064, 2752), (2048, 2732)}),
}
# Show the active day and night, then the reset at the default day boundary.
SCENES = [
    ("01-Day", 12, None),
    ("02-Night", 21, None),
    ("03-Day-begins", 7, None),
    ("04-Schedule", 12, "fixed"),
    ("05-Sunrise-and-sunset", 12, "sun"),
    ("06-Enable-iCloud", 12, "enable"),
    ("07-iCloud-synced", 21, "synced"),
]


def sim(*args, **kwargs):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True,
                                   timeout=540, **kwargs).strip()


def replace_once(path, before, after):
    text = path.read_text()
    if text.count(before) != 1:
        raise RuntimeError(f"Update the screenshot input for {path.name}: {before}")
    path.write_text(text.replace(before, after))


def build(work):
    # All launch inputs are confined to this disposable simulator copy.
    for folder in ("DayNightTimer.xcodeproj", "DayNightTimer", "DayNightTimerWidget", "Shared"):
        shutil.copytree(ROOT / folder, work / folder, ignore=shutil.ignore_patterns("xcuserdata"))
    view = work / "DayNightTimer/ContentView.swift"
    # Replace only the clock input. Keep the app's rounding and schedule calculations intact.
    replace_once(view, "tick.date", "exampleDate")
    replace_once(view, "{ tick in", """{ tick in
            let exampleDate = Calendar.current.date(
                bySettingHour: Int(ProcessInfo.processInfo.environment["DNT_HOUR"] ?? "") ?? 12,
                minute: 0, second: 0, of: tick.date) ?? tick.date""")
    # Signal readiness from the visible SwiftUI view in the disposable build only.
    # A successful simctl launch can still leave a blank launch screen for many seconds.
    def on_appear(screen):
        return f""".onAppear {{
                let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("tmp/dnt-{screen}")
                try? Data().write(to: url)
            }}"""

    app = work / "DayNightTimer/DayNightTimerApp.swift"
    replace_once(app, "ContentView(settings: schedule.settings)",
                 "ContentView(settings: schedule.settings).statusBarHidden(true)" + on_appear("timer"))
    replace_once(view, "var showSettings = false",
                 'var showSettings = ProcessInfo.processInfo.environment["DNT_SETTINGS"] == "1"')
    # Keep every capture offline. Use the real sheet with an unsaved toggle or
    # a completed sync and example London coordinates, never a tester's account.
    replace_once(app, "schedule.setActive(phase == .active)", "schedule.setActive(false)")
    replace_once(work / "DayNightTimer/ScheduleSync.swift", "init() {", """init() {
        if let scene = ProcessInfo.processInfo.environment["DNT_SCENE"] {
            if scene == "synced" {
                settings = TimerSettings(mode: .sun, latitude: 51.5, longitude: -0.1)
                checkpoint = Checkpoint()
                status = "Up to date"
            }
            return
        }""")
    sheet = work / "DayNightTimer/SettingsView.swift"
    replace_once(sheet, "_draft = State(initialValue: settings)",
                 """let scene = ProcessInfo.processInfo.environment["DNT_SCENE"]
        var initial = settings
        if scene == "sun" { initial.mode = .sun }
        _draft = State(initialValue: initial)""")
    replace_once(sheet, "_syncEnabled = State(initialValue: syncEnabled)",
                 '_syncEnabled = State(initialValue: syncEnabled || scene == "enable")')
    replace_once(sheet, ".preferredColorScheme(.dark)",
                 ".preferredColorScheme(.dark).statusBarHidden(true)" + on_appear("settings"))
    subprocess.run(["xcodebuild", "-quiet", "-project", "DayNightTimer.xcodeproj",
                    "-scheme", "DayNightTimer", "-configuration", "Debug",
                    "-destination", "generic/platform=iOS Simulator",
                    "-derivedDataPath", str(work / "DerivedData"),
                    "ARCHS=" + os.uname().machine, "ONLY_ACTIVE_ARCH=YES",
                    "CODE_SIGNING_ALLOWED=NO", "build"], cwd=work, check=True)
    return work / "DerivedData/Build/Products/Debug-iphonesimulator/DayNightTimer.app"


def create_device(family, names):
    info = json.loads(sim("list", "-j"))
    runtimes = [r for r in info["runtimes"] if r.get("isAvailable") and
                r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-")]
    for runtime in sorted(runtimes, key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True):
        for name in names:
            for device in info["devicetypes"]:
                if device["name"] != name:
                    continue
                try:
                    return sim("create", "Day Night Timer " + family,
                               device["identifier"], runtime["identifier"])
                except subprocess.CalledProcessError:
                    continue
    raise RuntimeError(f"Install an iOS Simulator runtime with a supported {family} in Xcode.")


def settings_visible(path):
    # Average the centre patch so one light glyph can't invalidate the sheet.
    with tempfile.TemporaryDirectory() as tmp:
        sample = Path(tmp) / "centre.bmp"
        subprocess.run(["sips", "-c", "96", "96", "-s", "format", "bmp", str(path),
                        "--out", str(sample)], check=True, stdout=subprocess.DEVNULL)
        data = sample.read_bytes()
        offset = int.from_bytes(data[10:14], "little")
        bits = int.from_bytes(data[28:30], "little")
        if data[:2] != b"BM" or bits not in (24, 32):
            raise RuntimeError("Unexpected format for the settings preview.")
        # Width 96 keeps both bitmap formats aligned without row padding.
        stride = bits // 8
        pixels = data[offset:offset + 96 * 96 * stride]
        return all(sum(pixels[channel::stride]) < 110 * 96 * 96 for channel in range(3))


def capture(device, output, scene, hour, settings, sizes):
    print(f"Opening {scene} at {hour:02d}:00")
    screen = "settings" if settings else "timer"
    ready = Path(sim("get_app_container", device, BUNDLE, "data")) / "tmp" / f"dnt-{screen}"
    ready.unlink(missing_ok=True)
    env = dict(os.environ, SIMCTL_CHILD_DNT_HOUR=str(hour),
               SIMCTL_CHILD_DNT_SETTINGS=str(int(settings is not None)),
               SIMCTL_CHILD_DNT_SCENE=settings or "timer")
    sim("launch", "--terminate-running-process", device, BUNDLE,
        "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB", env=env)
    deadline = time.monotonic() + 150
    while not ready.exists():
        if time.monotonic() >= deadline:
            raise RuntimeError(f"{scene} did not appear on the {output.name} simulator.")
        time.sleep(0.5)
    # Allow the first frame and any sheet animation to settle after onAppear.
    for delay in (10 if settings else 4, 8, 15):
        time.sleep(delay)
        for ext in ("png", "jpeg"):
            path = output / f"{scene}.{ext}"
            try:
                sim("io", device, "screenshot", "--mask=ignored", f"--type={ext}", str(path))
            except subprocess.CalledProcessError:
                sim("io", device, "screenshot", f"--type={ext}", str(path))
            data = subprocess.check_output(["sips", "-g", "pixelWidth", "-g", "pixelHeight",
                                            "-g", "hasAlpha", str(path)], text=True)
            props = dict(line.strip().split(": ", 1) for line in data.splitlines() if ": " in line)
            size = (int(props["pixelWidth"]), int(props["pixelHeight"]))
            if size not in sizes:
                raise RuntimeError(f"Unexpected resolution for {path}: {size}")
            # A plain white iPhone launch image can exceed 45 KB just from the sensor cutout.
            if (props.get("hasAlpha") == "no" and path.stat().st_size > size[0] * size[1] // 40
                    and (not settings or settings_visible(path))):
                print(f"{output.name} {path.name}: {size[0]} × {size[1]}")
                return
            path.unlink()
    raise RuntimeError(f"Could not capture an opaque, nonblank {scene} screen.")


def main():
    with tempfile.TemporaryDirectory(prefix="day-night-") as tmp:
        work = Path(tmp)
        app = build(work)
        for family, (names, sizes) in DEVICES.items():
            directory = work / family
            directory.mkdir()
            device = create_device(family, names)
            try:
                print(f"Preparing {family} simulator")
                sim("bootstatus", device, "-b")
                sim("install", device, str(app))
                for scene, hour, settings in SCENES:
                    capture(device, directory, scene, hour, settings, sizes)
            finally:
                # Only devices created by this invocation are touched.
                for command in ("shutdown", "delete"):
                    subprocess.run(["xcrun", "simctl", command, device], check=False)
        OUTPUT.mkdir(parents=True, exist_ok=True)
        for family in DEVICES:
            target = OUTPUT / family
            target.mkdir(exist_ok=True)
            # Discard only superseded outputs from the old four-screen capture.
            for name in ("03-Schedule", "04-Sunrise-and-sunset"):
                for ext in ("png", "jpeg"):
                    (target / f"{name}.{ext}").unlink(missing_ok=True)
            for image in (work / family).iterdir():
                for ext in ("png", "jpeg"):
                    old = target / (image.stem + "." + ext)
                    if old.is_file():
                        old.unlink()
                shutil.copy2(image, target / image.name)
        print(f"Finished. Screenshots are in {OUTPUT}")


if __name__ == "__main__":
    main()
