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
SCENES = [("01-Day", "12:00"), ("02-Night", "21:00"), ("03-Schedule", "12:00"),
          ("04-Sunrise-and-sunset", "12:00")]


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
    replace_once(view, "let date = tick.date", """let date = Calendar.current.date(
                bySettingHour: Int(ProcessInfo.processInfo.environment["DNT_HOUR"] ?? "") ?? 12,
                minute: 0, second: 0, of: tick.date) ?? tick.date""")
    # Hide the host's clock when the example time differs from the actual time.
    replace_once(work / "DayNightTimer/DayNightTimerApp.swift",
                 "ContentView(settings: $settings)",
                 "ContentView(settings: $settings).statusBarHidden(true)")
    replace_once(view, "var showSettings = false",
                 'var showSettings = ProcessInfo.processInfo.environment["DNT_SETTINGS"] == "1"')
    replace_once(work / "DayNightTimer/SettingsView.swift",
                 "_draft = State(initialValue: settings.wrappedValue)",
                 """var initial = settings.wrappedValue
        if ProcessInfo.processInfo.environment["DNT_SUN"] == "1" { initial.mode = .sun }
        _draft = State(initialValue: initial)""")
    replace_once(work / "DayNightTimer/SettingsView.swift",
                 ".preferredColorScheme(.dark)",
                 ".preferredColorScheme(.dark).statusBarHidden(true)")
    subprocess.run(["xcodebuild", "-quiet", "-project", "DayNightTimer.xcodeproj",
                    "-scheme", "DayNightTimer", "-configuration", "Debug",
                    "-destination", "generic/platform=iOS Simulator",
                    "-derivedDataPath", str(work / "DerivedData"),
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


def capture(device, output, scene, clock, sizes):
    print(f"Opening {scene} at {clock}")
    env = dict(os.environ, SIMCTL_CHILD_DNT_HOUR=clock[:2],
               SIMCTL_CHILD_DNT_SETTINGS=str(int(scene.startswith(("03", "04")))),
               SIMCTL_CHILD_DNT_SUN=str(int(scene.startswith("04"))))
    sim("launch", "--terminate-running-process", device, BUNDLE,
        "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB", env=env)
    for delay in (12 if scene.startswith("01") else 7, 5, 8):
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
            if props.get("hasAlpha") == "no" and path.stat().st_size > 45000:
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
                for scene, clock in SCENES:
                    capture(device, directory, scene, clock, sizes)
            finally:
                # Only devices created by this invocation are touched.
                for command in ("shutdown", "delete"):
                    subprocess.run(["xcrun", "simctl", command, device], check=False)
        OUTPUT.mkdir(parents=True, exist_ok=True)
        for family in DEVICES:
            target = OUTPUT / family
            target.mkdir(exist_ok=True)
            for image in (work / family).iterdir():
                for ext in ("png", "jpeg"):
                    old = target / (image.stem + "." + ext)
                    if old.is_file():
                        old.unlink()
                shutil.copy2(image, target / image.name)
        print(f"Finished. Screenshots are in {OUTPUT}")


if __name__ == "__main__":
    main()
