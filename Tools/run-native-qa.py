#!/usr/bin/env python3
"""Single coordinated Afterglow QA batch. No lock waiter, signing or publication.

Preparation is inert. Execution requires a concrete publisher-completion/slot
receipt and an immutable candidate source pin. All commands run on this Mac.
"""
from pathlib import Path
import argparse
import datetime as dt
import hashlib
import json
import os
import platform
import plistlib
import re
import zipfile
import signal
import stat
import struct
import subprocess
import sys
import time
import uuid
from qa_slot import validate_slot_receipt

PROJECT = Path(__file__).resolve().parents[1]
EVIDENCE = PROJECT / "Evidence/isolated-5e2ff0092f08"
LOCK = Path("/tmp/dot-ios-build.lock")
OWNER = "afterglow-isolated-5e2ff0092f08"
WORKSPACE = "5e2ff0092f08"
PHASES = ("core", "compact", "campaign", "performance", "large", "release")
FLOW = "EchoCourierUITests/FlowTests/"
CAMPAIGN = "testFullCampaignThroughStepControlsAndPersistence"
LARGE = [
    "testRealFirstDeliveryUnlocksNextRouteAndPersists",
    "testLargeAccessibilityTextAndStepControls",
    "testStepSwipeHopMovesOnceAndReleases",
    "testOptionalRewardDemoPreservesNormalPlayAndCampaignProgress",
    "testPortraitLayoutKeepsControlsInsideWindowDuringRotation",
]

def now():
    return dt.datetime.now(dt.timezone.utc).isoformat()

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def write_json(path, value):
    temp = path.with_name(path.name + ".pending-" + str(os.getpid()))
    temp.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")
    temp.replace(path)

def source_manifest():
    paths = [PROJECT / "Package.swift", PROJECT / "project.yml",
             PROJECT / "EchoCourier.xcodeproj/project.pbxproj",
             PROJECT / "Tools/verify-step-routes.swift",
             PROJECT / "Tools/run-native-qa.py", PROJECT / "Tools/qa_slot.py"]
    for folder in ["App", "Sources", "Tests", "EchoCourierUITests", "Assets.xcassets",
                   "EchoCourier.xcodeproj/xcshareddata"]:
        root = PROJECT / folder
        if root.exists():
            paths.extend(p for p in root.rglob("*") if p.is_file())
    return {str(p.relative_to(PROJECT)): sha(p) for p in sorted(set(paths))}

def plist(path):
    with path.open("rb") as handle:
        return plistlib.load(handle)

class Batch:
    def __init__(self, args):
        self.args = args
        self.token = uuid.uuid4().hex
        self.run_id = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + self.token[:6]
        self.out = EVIDENCE / ("native-" + self.run_id)
        EVIDENCE.mkdir(parents=True, exist_ok=True)
        self.out.mkdir(exist_ok=False)
        self.work = Path("/tmp") / (OWNER + "-" + self.run_id)
        self.work.mkdir(exist_ok=False)
        self.derived = self.work / "DerivedData"
        self.release_derived = self.work / "ReleaseDerivedData"
        self.result = {"owner": OWNER, "run_id": self.run_id, "started_at": now(),
                       "status": "preflight", "checks": [], "simulators": {},
                       "physical_device_qa": "unrun", "live_assistive_technology": "unrun",
                       "signing": "disabled", "production_advertising": "disabled",
                       "runner_sha256": sha(Path(__file__)), "android_validation": "separate"}
        self.lock_identity = None
        self.owner_identity = None
        self.owner_payload = None
        self.current_process = None
        self.owned_simulators = set()
        self.booted_owned = set()
        self.shutdown_attempts = {}
        self.deadline = None
        self.source = None

    def save(self):
        write_json(self.out / "results.json", self.result)

    def acquire(self):
        # Block handled termination signals only across atomic ownership bookkeeping.
        previous_mask = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGINT, signal.SIGTERM})
        try:
            require(self.deadline is not None and self.deadline - time.monotonic() >= 180,
                    "The acknowledged window no longer has enough time")
            LOCK.mkdir(mode=0o700)  # One attempt, no waiter or reclamation.
            entry = LOCK.lstat()
            self.lock_identity = (entry.st_dev, entry.st_ino)
            record = {"owner": OWNER, "pid": os.getpid(), "token": self.token,
                      "started_at": now(), "evidence": str(self.out),
                      "slot_receipt": str(self.args.slot_receipt)}
            self.owner_payload = (json.dumps(record, sort_keys=True) + "\n").encode()
            flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
            fd = os.open(LOCK / "owner.json", flags, 0o600)
            with os.fdopen(fd, "wb") as handle:
                entry = os.fstat(handle.fileno())
                self.owner_identity = (entry.st_dev, entry.st_ino)
                handle.write(self.owner_payload)
                handle.flush()
                os.fsync(handle.fileno())
            self.result["lock_acquired_at"] = now()
            self.result["status"] = "running"
            self.save()
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)
        print("ACQUIRED own shared build lock", flush=True)

    def release(self):
        if self.lock_identity is None:
            return
        entry = LOCK.lstat()
        require(stat.S_ISDIR(entry.st_mode) and
                (entry.st_dev, entry.st_ino) == self.lock_identity,
                "Lock identity changed; replacement left untouched")
        require(self.current_process is None, "Owned child still tracked; lock retained")
        require(not self.booted_owned, "Owned simulator cleanup incomplete; lock retained")
        # Verify the exact metadata and directory identity before unlinking only ours.
        directory = os.open(LOCK, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            entry = os.fstat(directory)
            require((entry.st_dev, entry.st_ino) == self.lock_identity, "Lock directory changed")
            require(os.listdir(directory) == ["owner.json"], "Unexpected lock contents; retained")
            fd = os.open("owner.json", os.O_RDONLY | os.O_NOFOLLOW, dir_fd=directory)
            with os.fdopen(fd, "rb") as handle:
                entry = os.fstat(handle.fileno())
                require((entry.st_dev, entry.st_ino) == self.owner_identity and
                        handle.read() == self.owner_payload, "Lock owner changed; retained")
            os.unlink("owner.json", dir_fd=directory)
        finally:
            os.close(directory)
        LOCK.rmdir()
        self.result["lock_released_at"] = now()
        self.lock_identity = None
        self.save()
        print("RELEASED own shared build lock", flush=True)

    @staticmethod
    def group_exists(pid):
        try:
            os.killpg(pid, 0)
            return True
        except ProcessLookupError:
            return False

    def finish_owned_child(self):
        process = self.current_process
        require(process is not None and process.poll() is not None, "Parent has not exited")
        end = time.monotonic() + 3
        while self.group_exists(process.pid) and time.monotonic() < end:
            time.sleep(0.1)
        if self.group_exists(process.pid):
            # A successful parent exit alone is not proof that its children ended.
            self.stop_owned_child()
            return False
        self.current_process = None
        return True

    def stop_owned_child(self):
        process = self.current_process
        if process is None:
            return
        # Only the new process group started by this batch. Reserve time for KILL.
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        end = time.monotonic() + 8
        if self.deadline is not None:
            end = min(end, self.deadline - 15)
        while self.group_exists(process.pid) and time.monotonic() < end:
            process.poll()
            time.sleep(0.1)
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        remaining = 10 if self.deadline is None else max(0, min(10, self.deadline - time.monotonic() - 5))
        process.wait(timeout=remaining)
        end = time.monotonic() + remaining
        if self.deadline is not None:
            end = min(end, self.deadline - 5)
        while self.group_exists(process.pid) and time.monotonic() < end:
            time.sleep(0.1)
        require(not self.group_exists(process.pid), "Owned process group still present; lock retained")
        self.current_process = None

    def run(self, name, command, timeout=300, json_output=False, cleanup=False, env=None):
        if self.deadline is not None:
            reserve = 35 if cleanup else 150
            timeout = min(timeout, max(0, self.deadline - time.monotonic() - reserve))
            require(timeout > 0, "Batch deadline reached; no new command started")
        # Every command, including repeated cleanup, gets unique evidence paths.
        serial = len(self.result["checks"]) + 1
        stem = f"{serial:02d}-{name}"
        output = self.out / (stem + (".json" if json_output else ".log"))
        errors = self.out / (stem + ".stderr.log")
        # Stable non-overwriting logical names are copied only after completion below.
        item = {"name": name, "command": [str(x) for x in command],
                "started_at": now(), "timeout_seconds": timeout, "state": "starting",
                "stdout": str(output), "stderr": str(errors)}
        self.result["checks"].append(item)
        self.save()
        print("START", name, flush=True)
        code = None
        try:
            with output.open("x") as stdout, errors.open("x") as stderr:
                self.current_process = subprocess.Popen(
                    [str(x) for x in command], cwd=PROJECT, stdout=stdout, stderr=stderr,
                    start_new_session=True, env=env)
                item["pid"] = self.current_process.pid
                item["state"] = "running"
                self.save()
                try:
                    code = self.current_process.wait(timeout=timeout)
                    group_ended = self.finish_owned_child()
                    item["process_group_ended_normally"] = group_ended
                    if not group_ended:
                        item["owned_descendants_required_cleanup"] = True
                        code = code or 125
                except subprocess.TimeoutExpired:
                    item["timed_out"] = True
                    self.stop_owned_child()
                    code = 124
                except BaseException as error:
                    item["interrupted"] = str(error) or type(error).__name__
                    self.stop_owned_child()
                    raise
        except BaseException as error:
            item["error"] = str(error) or type(error).__name__
            raise
        finally:
            item.update(exit_code=code, finished_at=now(), state="finished" if code is not None else "interrupted")
            self.save()
            if output.exists():
                alias = self.out / (name + (".json" if json_output else ".log"))
                if not alias.exists(): alias.symlink_to(output.name)
            if errors.exists():
                alias = self.out / (name + ".stderr.log")
                if not alias.exists(): alias.symlink_to(errors.name)
        print("RESULT", name, code, flush=True)
        if code:
            print((output.read_text(errors="replace") + errors.read_text(errors="replace"))[-6000:], flush=True)
        return code

    def json_command(self, name, command, timeout=90, cleanup=False):
        require(self.run(name, command, timeout, True, cleanup) == 0, "Failed command: " + name)
        return json.loads((self.out / (name + ".json")).read_text())

    def guard_source(self, label):
        observed = source_manifest()
        write_json(self.out / (label + "-source.json"), observed)
        require(observed == self.source, "Source changed during native validation: " + label)

    def identity(self, release=False):
        derived = self.release_derived if release else self.derived
        configuration = "Release" if release else "Debug"
        app = derived / "Build/Products" / (configuration + "-iphonesimulator/EchoCourier.app")
        info = plist(app / "Info.plist")
        keys = ["CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion",
                "CFBundleExecutable", "UIDeviceFamily", "MinimumOSVersion",
                "UISupportedInterfaceOrientations", "NSUserTrackingUsageDescription",
                "GADApplicationIdentifier", "CFBundleIcons"]
        record = {"path": str(app), "configuration": configuration,
                  "info": {k: info.get(k) for k in keys},
                  "files": {str(p.relative_to(app)): sha(p) for p in sorted(app.rglob("*")) if p.is_file()}}
        write_json(self.out / (configuration.lower() + "-built-identity.json"), record)
        require(info.get("UIDeviceFamily") == [1] and
                all(type(x) is int for x in info["UIDeviceFamily"]), "Built app is not iPhone-only")
        require(info.get("MinimumOSVersion") == "18.0", "Unexpected minimum iOS")
        require(info.get("UISupportedInterfaceOrientations") == ["UIInterfaceOrientationPortrait"],
                "Built app orientation differs from portrait-only scope")
        require(info.get("CFBundleIdentifier") == "dev.local.EchoCourier", "Unexpected app identity")
        require(not info.get("NSUserTrackingUsageDescription") and not info.get("GADApplicationIdentifier"),
                "Unexpected production advertising/tracking configuration")
        primary_icon = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
        require(primary_icon.get("CFBundleIconName") == "AppIcon" and
                bool(primary_icon.get("CFBundleIconFiles")) and (app / "Assets.car").is_file(),
                "Original app icon/catalog missing from the built application")
        if not release:
            runner = app.parent / "EchoCourierUITests-Runner.app/Info.plist"
            require(plist(runner).get("UIDeviceFamily") == [1], "UI runner is not iPhone-only")
        archive_path = self.out / (configuration + "-application.zip")
        if not archive_path.exists():
            with zipfile.ZipFile(archive_path, "x", zipfile.ZIP_DEFLATED) as archive:
                for path in sorted(app.rglob("*")):
                    if path.is_file(): archive.write(path, str(Path(app.name) / path.relative_to(app)))
        record["application_archive"] = {"path": str(archive_path), "sha256": sha(archive_path)}
        write_json(self.out / (configuration.lower() + "-built-identity.json"), record)
        return record

    def device_archive(self):
        archive = self.out / "Afterglow-Dispatch-Unsigned.xcarchive"
        command = ["xcodebuild", "archive", "-configuration", "Release",
                   "-project", PROJECT / "EchoCourier.xcodeproj", "-scheme", "EchoCourier",
                   "-destination", "generic/platform=iOS", "-archivePath", archive,
                   "-derivedDataPath", self.work / "DeviceDerivedData",
                   "-resultBundlePath", self.out / "DeviceArchive.xcresult", "-jobs", "4",
                   "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO"]
        require(self.run("unsigned-device-archive", command, 480) == 0,
                "Unsigned iPhone device archive failed")
        app = archive / "Products/Applications/EchoCourier.app"
        info = plist(app / "Info.plist")
        require(info.get("UIDeviceFamily") == [1] and info.get("MinimumOSVersion") == "18.0",
                "Device archive family/minimum OS mismatch")
        require(info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"] and
                info.get("DTPlatformName") == "iphoneos", "Archive is not an iPhone device build")
        require(info.get("CFBundleIdentifier") == "dev.local.EchoCourier" and
                not info.get("GADApplicationIdentifier") and not info.get("NSUserTrackingUsageDescription"),
                "Unexpected device archive identity or production advertising configuration")
        require((app / "Assets.car").is_file() and (app / "PrivacyInfo.xcprivacy").is_file(),
                "Device archive icon catalog or privacy manifest missing")
        require(not (app / "embedded.mobileprovision").exists(),
                "Unexpected provisioning profile in unsigned archive")
        record = {"path": str(archive), "environment": "iphone-device-archive",
                  "signing": "disabled", "installable_distribution_candidate": False,
                  "info": info, "files": {str(p.relative_to(archive)): sha(p)
                    for p in sorted(archive.rglob("*")) if p.is_file()},
                  "status": "built; physical-device and publishing gates remain"}
        write_json(self.out / "unsigned-device-archive-identity.json", record)
        self.result["unsigned_device_archive"] = {"path": str(archive),
            "receipt": "unsigned-device-archive-identity.json", "signed": False}
        self.save()

    def simulator(self, role, device_types, runtime):
        preferred = {
            "compact": ["iPhone SE (3rd generation)"],
            "standard": ["iPhone 17", "iPhone 16", "iPhone 15", "iPhone 17 Pro", "iPhone 16 Pro"],
            "large": ["iPhone 17 Pro Max", "iPhone 16 Pro Max", "iPhone 15 Pro Max"],
        }[role]
        selected = next((d for name in preferred for d in device_types if d["name"] == name), None)
        require(selected is not None, "No requested authorized simulator profile available: " + role)
        name = "Afterglow Continuation " + role.capitalize() + " " + self.run_id
        command = ["xcrun", "simctl", "create", name, selected["identifier"], runtime["identifier"]]
        require(self.run(role + "-create", command, 90) == 0, "Simulator creation failed")
        udid = (self.out / (role + "-create.log")).read_text().strip()
        uuid.UUID(udid)
        self.owned_simulators.add(udid)
        self.result["simulators"][role] = {"name": name, "udid": udid,
            "device_type": selected, "runtime": runtime, "environment": "simulator"}
        self.save()
        return udid

    def boot(self, role, udid):
        require(udid in self.owned_simulators, "Refusing unowned simulator")
        self.booted_owned.add(udid)
        require(self.run(role + "-boot", ["xcrun", "simctl", "boot", udid], 90) == 0, "Boot failed")
        require(self.run(role + "-bootstatus", ["xcrun", "simctl", "bootstatus", udid, "-b"], 150) == 0,
                "Boot status failed")
        require(self.run(role + "-status-bar", ["xcrun", "simctl", "status_bar", udid, "override",
            "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
            "--batteryState", "charged", "--batteryLevel", "100"], 30) == 0, "Status bar override failed")

    def shutdown(self, udid):
        if udid not in self.booted_owned:
            return
        attempt = self.shutdown_attempts.get(udid, 0) + 1
        self.shutdown_attempts[udid] = attempt
        suffix = udid + "-attempt-" + str(attempt)
        self.run("shutdown-" + suffix, ["xcrun", "simctl", "shutdown", udid], 45, cleanup=True)
        values = self.json_command("verify-shutdown-" + suffix,
                                  ["xcrun", "simctl", "list", "devices", "-j"], 30, cleanup=True)
        found = [d for items in values["devices"].values() for d in items if d["udid"] == udid]
        require(len(found) == 1 and found[0]["state"] == "Shutdown",
                "Owned simulator shutdown not verified: " + udid)
        self.booted_owned.remove(udid)

    def tests(self, label, udid, selectors, expected, timeout):
        bundle = self.out / (label + ".xcresult")
        runs = list((self.derived / "Build/Products").glob("*.xctestrun"))
        require(len(runs) == 1, "Expected one built xctestrun")
        command = ["xcodebuild", "test-without-building", "-xctestrun", runs[0],
                   "-destination", "id=" + udid, "-destination-timeout", "90",
                   "-resultBundlePath", bundle, "-parallel-testing-enabled", "NO",
                   "-collect-test-diagnostics", "never", "-test-timeouts-enabled", "YES",
                   "-default-test-execution-time-allowance", "900",
                   "-maximum-test-execution-time-allowance", "1200", "CODE_SIGNING_ALLOWED=NO"]
        command.extend(selectors)
        code = self.run(label, command, timeout)
        # Export truthful receipts even when a test fails.
        if bundle.exists():
            export_code = self.run(label + "-attachments", ["xcrun", "xcresulttool", "export", "attachments",
                     "--path", bundle, "--output-path", self.out / (label + "-attachments")], 90)
            summary = self.json_command(label + "-summary", ["xcrun", "xcresulttool", "get",
                       "test-results", "summary", "--path", bundle, "--format", "json"], 60)
            # Preserve the real test result before secondary export/capture checks.
            self.result.setdefault("test_summaries", {})[label] = summary
            self.save()
            captures = self.screenshots(label)
            write_json(self.out / (label + "-screenshot-inventory.json"), captures)
            require(export_code == 0 and bool(captures), label + ": authentic screenshot export missing")
            if label == "campaign-ui":
                manifest = self.out / (label + "-attachments/manifest.json")
                names = manifest.read_text() if manifest.exists() else ""
                required = [f"Campaign-{number:02d}-{suffix}"
                            for number in range(1, 13) for suffix in ["Gameplay", "Completed"]]
                required += ["Campaign-06-Moving-echo-before-interruption",
                             "Campaign-06-Moving-echo-restored", "Campaign-completed-room-replayed",
                             "Campaign-retained-after-replay-Progress",
                             "Campaign-retained-after-replay-Last-district"]
                missing = [name for name in required if name not in names]
                write_json(self.out / "campaign-capture-check.json", {"required": required, "missing": missing})
                require(not missing, "Required campaign captures missing: " + ", ".join(missing))
            if label == "sustained-performance":
                metric_path = self.out / (label + "-metrics")
                metric_code = self.run(label + "-metrics", ["xcrun", "xcresulttool", "export", "metrics",
                    "--path", bundle, "--output-path", metric_path], 60)
                metric_files = ([metric_path] if metric_path.is_file() else
                                [p for p in metric_path.rglob("*") if p.is_file()])
                write_json(self.out / "metric-export-inventory.json",
                           [{"path": str(p), "bytes": p.stat().st_size, "sha256": sha(p)}
                            for p in metric_files])
                require(metric_code == 0 and any(p.stat().st_size for p in metric_files),
                        "Real performance metric export missing; no performance result accepted")
        else:
            summary = {}
        self.guard_source(label + "-after")
        require(code == 0 and summary.get("totalTestCount") == expected and
                summary.get("passedTests") == expected and summary.get("failedTests") == 0 and
                summary.get("skippedTests", 0) == 0, label + " failed, skipped or did not execute its full selection")

    def screenshots(self, label):
        root = self.out / (label + "-attachments")
        captures = []
        for path in sorted(root.rglob("*.png")):
            header = path.read_bytes()[:24]
            require(header[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG attachment")
            width, height = struct.unpack(">II", header[16:24])
            captures.append({"path": str(path.relative_to(self.out)), "pixel_width": width,
                             "pixel_height": height, "sha256": sha(path), "bytes": path.stat().st_size})
        return captures

    def execute(self):
        require(platform.system() == "Darwin", "Native validation must execute on the authorized Mac")
        slot = validate_slot_receipt(self.args.slot_receipt, workspace=WORKSPACE,
            project_root=PROJECT, modes=self.args.phase)
        self.deadline = slot["deadline_monotonic"]
        self.source = json.loads(self.args.source_pin.read_text())
        require(self.source == source_manifest(), "Candidate no longer matches pinned source")
        self.result["slot_acknowledgment"] = slot
        self.result["source_pin_sha256"] = sha(self.args.source_pin)
        self.result["selected_phases"] = self.args.phase
        self.result["phase_status"] = {name: "unrun" for name in PHASES}
        self.save()
        self.acquire()
        with zipfile.ZipFile(self.out / "SourceUnderTest.zip", "x", zipfile.ZIP_DEFLATED) as archive:
            for relative in self.source:
                archive.write(PROJECT / relative, relative)
        self.run("xcode-version", ["xcodebuild", "-version"], 30)
        if "core" in self.args.phase:
            self.result["phase_status"]["core"] = "running"
            self.save()
            env = os.environ.copy()
            module_cache = self.work / "ModuleCache"
            env["CLANG_MODULE_CACHE_PATH"] = str(module_cache)
            env["SWIFTPM_MODULECACHE_OVERRIDE"] = str(module_cache)
            require(self.run("core-tests", ["swift", "test", "--package-path", PROJECT,
                "--scratch-path", self.work / "SwiftPackage", "--cache-path", self.work / "SwiftCache",
                "--jobs", "4"], 300, env=env) == 0, "Core regression failed")
            core_log = (self.out / "core-tests.log").read_text() + (self.out / "core-tests.stderr.log").read_text()
            totals = re.findall(r"Executed (\d+) tests?, with (\d+) failures?", core_log)
            require(bool(totals) and tuple(map(int, totals[-1])) == (84, 0),
                    "Expected all 84 core tests; inspect raw suite output")
            self.result["core_suite"] = {"executed": 84, "failures": 0}
            self.result["phase_status"]["core"] = "passed"
            self.guard_source("core-after")
            self.save()
        ui_phases = set(self.args.phase) & {"compact", "campaign", "performance", "large"}
        if ui_phases:
            self.json_command("runtime-inventory", ["xcrun", "simctl", "list", "runtimes", "-j"])
            self.json_command("simulator-inventory-before", ["xcrun", "simctl", "list", "devices", "-j"])
            types = self.json_command("device-type-inventory", ["xcrun", "simctl", "list", "devicetypes", "-j"])
            build = ["xcodebuild", "build-for-testing", "-project", PROJECT / "EchoCourier.xcodeproj",
                     "-scheme", "EchoCourier", "-destination", "generic/platform=iOS Simulator",
                     "-derivedDataPath", self.derived, "-resultBundlePath", self.out / "Build.xcresult",
                     "-jobs", "4", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO"]
            require(self.run("debug-build", build, 480) == 0, "Unsigned build failed")
            self.identity()
            self.guard_source("debug-build-after")
            runtime_data = json.loads((self.out / "runtime-inventory.json").read_text())["runtimes"]
            candidates = [x for x in runtime_data if x.get("isAvailable") and
                          x.get("identifier", "").startswith("com.apple.CoreSimulator.SimRuntime.iOS-")]
            runtime = next((x for x in candidates if x.get("version") == "26.5"), None)
            if runtime is None:
                runtime = next((x for x in candidates if x.get("version", "").startswith("26.")), None)
            require(runtime is not None, "Expected iOS 26 simulator runtime unavailable; review matrix")
            selected_roles = []
            if "compact" in ui_phases: selected_roles.append("compact")
            if ui_phases & {"campaign", "performance"}: selected_roles.append("standard")
            if "large" in ui_phases: selected_roles.append("large")
            for role in selected_roles:
                udid = self.simulator(role, types["devicetypes"], runtime)
                self.boot(role, udid)
                try:
                    if role == "compact":
                        self.result["phase_status"]["compact"] = "running"
                        self.tests("compact-ui", udid,
                            ["-only-testing:EchoCourierUITests/FlowTests", "-skip-testing:" + FLOW + CAMPAIGN],
                            16, 1080)
                        self.result["phase_status"]["compact"] = "passed"
                    elif role == "standard":
                        if "campaign" in ui_phases:
                            self.result["phase_status"]["campaign"] = "running"
                            self.tests("campaign-ui", udid,
                                ["-only-testing:" + FLOW + CAMPAIGN,
                                 "-only-testing:" + FLOW + "testPortraitLayoutKeepsControlsInsideWindowDuringRotation"],
                                2, 1200)
                            self.result["phase_status"]["campaign"] = "passed"
                        if "performance" in ui_phases:
                            self.result["phase_status"]["performance"] = "running"
                            self.tests("sustained-performance", udid,
                                ["-only-testing:EchoCourierUITests/PerformanceTests/testSustainedContinuousPlayMetrics"],
                                1, 420)
                            self.result["phase_status"]["performance"] = "passed"
                    else:
                        self.result["phase_status"]["large"] = "running"
                        self.tests("large-ui", udid, ["-only-testing:" + FLOW + name for name in LARGE], 5, 600)
                        self.result["phase_status"]["large"] = "passed"
                    self.save()
                finally:
                    self.shutdown(udid)
        if "release" in self.args.phase:
            self.result["phase_status"]["release"] = "running"
            self.save()
            release = ["xcodebuild", "build", "-configuration", "Release",
                       "-project", PROJECT / "EchoCourier.xcodeproj", "-scheme", "EchoCourier",
                       "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", self.release_derived,
                       "-resultBundlePath", self.out / "ReleaseBuild.xcresult", "-jobs", "4",
                       "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO"]
            require(self.run("release-build", release, 360) == 0, "Unsigned Release build failed")
            release_identity = self.identity(release=True)
            executable = Path(release_identity["path"]) / release_identity["info"]["CFBundleExecutable"]
            require(self.run("release-strings", ["/usr/bin/strings", executable], 30) == 0, "Release inspection failed")
            strings = (self.out / "release-strings.log").read_text(errors="replace")
            forbidden = [x for x in ["Optional reward demo", "Begin reward demo", "GADApplicationIdentifier",
                                     "ca-app-pub-"] if x in strings]
            write_json(self.out / "release-advertising-check.json",
                       {"mock_ui_strings_present": forbidden, "sdk_integration": "none in source/package",
                        "note": "String/source check; not a network capture or signed archive audit."})
            require(not forbidden, "Unexpected mock/live advertising marker in Release")
            self.device_archive()
            self.result["phase_status"]["release"] = "passed"
        self.guard_source("final")
        self.result["status"] = "selected-native-checks-passed-review-pending"
        self.result["visual_review"] = "pending authentic capture inspection" if ui_phases else "unrun"
        self.result["performance_review"] = ("pending raw metric assessment; no baseline inferred"
                                              if "performance" in self.args.phase else "unrun")

def finalize_result(result, source_before, read_manifest, failure=None, interrupted=False):
    """Finalize recorded state without launching tools; source drift invalidates acceptance."""
    phases = result.setdefault("phase_status", {name: "unrun" for name in PHASES})
    for name, state in phases.items():
        if state == "running":
            phases[name] = "interrupted" if interrupted else "failed"
    result["unrun_phases"] = [name for name in PHASES if phases.get(name, "unrun") == "unrun"]
    if source_before is not None:
        try:
            result["source_unchanged"] = read_manifest() == source_before
            if not result["source_unchanged"]:
                raise RuntimeError("Source changed before terminal verification completed")
        except Exception as error:
            result["source_unchanged"] = False
            result["final_source_error"] = str(error) or type(error).__name__
            failure = failure or result["final_source_error"]
            result["failure"] = failure
            if result.get("status") != "cleanup-incomplete":
                result["status"] = "failed"
    return failure


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--slot-receipt", type=Path, required=True)
    parser.add_argument("--source-pin", type=Path, required=True)
    parser.add_argument("--phase", action="append", choices=PHASES, required=True,
                        help="Only phases explicitly covered by the current slot; may be repeated")
    args = parser.parse_args()
    if len(args.phase) != len(set(args.phase)):
        parser.error("Specify each phase once")
    batch = Batch(args)
    def stop(signum, frame):
        raise KeyboardInterrupt("Owned batch received signal " + str(signum))
    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    failure = None
    interrupted = False
    try:
        batch.execute()
    except BaseException as error:
        interrupted = isinstance(error, KeyboardInterrupt)
        failure = str(error) or type(error).__name__
        batch.result["status"] = "blocked" if batch.lock_identity is None else "failed"
        batch.result["failure"] = failure
        print("STOP", failure, flush=True)
    finally:
        try:
            batch.stop_owned_child()
            for udid in list(batch.booted_owned):
                batch.shutdown(udid)
            batch.release()
        except BaseException as error:
            batch.result["cleanup_failure"] = str(error)
            batch.result["remaining_booted_owned_simulators"] = sorted(batch.booted_owned)
            batch.result["remaining_owned_process_group"] = batch.current_process.pid if batch.current_process else None
            batch.result["status"] = "cleanup-incomplete"
            failure = failure or str(error)
        batch.result["finished_at"] = now()
        failure = finalize_result(batch.result, batch.source, source_manifest, failure, interrupted)
        try:
            batch.save()
        except Exception as error:
            failure = failure or "Terminal receipt could not be written: " + repr(error)
            batch.result["terminal_receipt_error"] = repr(error)
            batch.result["status"] = "failed"
            print("QA_TERMINAL_RECEIPT", json.dumps(batch.result), flush=True)
        print("EVIDENCE", batch.out, flush=True)
    return 1 if failure else 0

if __name__ == "__main__":
    sys.exit(main())

