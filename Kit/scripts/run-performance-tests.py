#!/usr/bin/env python3
"""Test production sampling, history and widgets without launching Stats.

Run without arguments for isolated core tests. Pass --products pointing at
the Release build products to also test the actual Kit.framework views.
"""
import argparse
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[2]
TESTS = ROOT / "Tests/Performance"


def run(products=None, only=None):
    platform = Path(subprocess.check_output(
        ["xcrun", "--sdk", "macosx", "--show-sdk-platform-path"], text=True).strip())
    frameworks = platform / "Developer/Library/Frameworks"
    private_frameworks = platform / "Developer/Library/PrivateFrameworks"
    libraries = platform / "Developer/usr/lib"
    with tempfile.TemporaryDirectory(prefix="stats-performance-tests-") as directory:
        build = Path(directory)
        env = dict(os.environ, SWIFT_MODULECACHE_PATH=str(build / "cache"))
        command = ["xcrun", "swiftc", "-swift-version", "5", "-g",
                   "-module-cache-path", str(build / "cache"),
                   "-I", str(libraries), "-L", str(libraries),
                   "-Xlinker", "-rpath", "-Xlinker", str(libraries),
                   "-F", str(frameworks), "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
                   "-Xlinker", "-rpath", "-Xlinker", str(private_frameworks)]
        executed_tests = 0

        def execute(test_file, suite, sources, extra=(), app=False, label=None, timeout=45):
            nonlocal executed_tests
            if only and not {suite, label}.intersection(only.split(",")):
                return
            count = len(re.findall(r"^    func test\w+\(", test_file.read_text(), re.MULTILINE))
            if not count:
                raise RuntimeError("No performance tests discovered")
            bundle_id = "com.itvx.stats.performance-tests." + (label or suite).lower()
            setup = (
                "import AppKit\n"
                f'let testDomain = "{bundle_id}"\n'
                "precondition(Bundle.main.bundleIdentifier == testDomain)\n"
                "UserDefaults.standard.removePersistentDomain(forName: testDomain)\n"
                "NSApplication.shared.setActivationPolicy(.prohibited)\n"
            ) if app else ""
            cleanup = "UserDefaults.standard.removePersistentDomain(forName: testDomain)\n" if app else ""
            (build / "main.swift").write_text(
                "import XCTest\nimport Darwin\n" + setup +
                f"let suite = {suite}.defaultTestSuite\nsuite.run()\n" + cleanup +
                f"exit(suite.testRun?.hasSucceeded == true && suite.testRun?.executionCount == {count} ? 0 : 1)\n")
            executable = build / suite
            if app:
                bundle = build / "PerformanceTests.app"
                executable = bundle / "Contents/MacOS/PerformanceTests"
                executable.parent.mkdir(parents=True, exist_ok=True)
                (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleIdentifier": bundle_id,
                    "CFBundleExecutable": "PerformanceTests", "CFBundlePackageType": "APPL",
                    "LSBackgroundOnly": True,
                }))
                if products:
                    resources = bundle / "Contents/Resources"
                    resources.mkdir(exist_ok=True)
                    shutil.copy2(Path(products) / "Stats.app/Contents/Resources/Assets.car", resources / "Assets.car")
            print(f"Running {count} tests: {label or suite}", flush=True)
            subprocess.run(command + list(extra) + [str(p) for p in sources] +
                           [str(test_file), str(build / "main.swift"), "-o", str(executable)],
                           check=True, env=env, timeout=180)
            try:
                subprocess.run([str(executable)], check=True, env=env, timeout=timeout)
                executed_tests += count
            finally:
                if app:
                    subprocess.run(["/usr/bin/defaults", "delete", bundle_id],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

        execute(TESTS / "RuntimeTests.swift", "PerformanceTests", [
            ROOT / "Kit/plugins/ReaderWorkQueue.swift", ROOT / "Kit/plugins/Repeater.swift",
            ROOT / "Kit/module/reader.swift", ROOT / "Kit/Widgets/MiniValuePresentation.swift",
            TESTS / "Support.swift",
        ])
        execute(TESTS / "EnergyTests.swift", "EnergyTests", [ROOT / "Kit/plugins/EnergySampling.swift"])
        execute(TESTS / "ChartHistoryTests.swift", "ChartHistoryTests", [
            ROOT / "Kit/plugins/ChartHistoryBuffer.swift",
        ])
        execute(TESTS / "BatteryPowerTests.swift", "BatteryPowerTests", [ROOT / "Modules/Battery/power.swift"])
        # The disk models and the activity reader, compiled with stand-ins for Kit.
        source = (ROOT / "Modules/Disk/main.swift").read_text()
        reader = (ROOT / "Modules/Disk/readers.swift").read_text()
        disk = build / "Disk.swift"
        disk.write_text(
            "import Cocoa\nimport DiskArbitration\nimport IOKit.storage\n" +
            "public struct stats: Codable" + source.split("public struct stats: Codable", 1)[1].split("public struct Disk_process", 1)[0] +
            "internal class ActivityReader" + reader.split("internal class ActivityReader", 1)[1].split("\nstruct io ", 1)[0])
        rates = build / "DiskRateTests.swift"
        rates.write_text((ROOT / "Tests/Disk.swift").read_text().replace("@testable import Disk", ""))
        disk_sources = [
            disk, TESTS / "DiskSupport.swift", TESTS / "Support.swift", ROOT / "Kit/module/reader.swift",
            ROOT / "Kit/plugins/ReaderWorkQueue.swift", ROOT / "Kit/plugins/Repeater.swift",
        ]
        execute(rates, "DiskTests", disk_sources)
        env["STATS_DISK_TEST_DIR"] = str(build)
        env["STATS_DISK_TEST_NAME"] = "StatsActivity-" + uuid.uuid4().hex[:10]
        try:
            execute(TESTS / "DiskActivityTests.swift", "DiskActivityTests", disk_sources, timeout=90)
        finally:
            # Also detach our own image if the test executable crashes.
            for suffix in ("", "-renamed"):
                mount = Path("/Volumes") / (env["STATS_DISK_TEST_NAME"] + suffix)
                if mount.exists():
                    subprocess.run(["/usr/bin/hdiutil", "detach", str(mount)], check=True, timeout=20)
        if products:
            products = Path(products).resolve()
            if not (products / "Kit.framework").is_dir():
                raise RuntimeError("Build Kit.framework before running widget tests")
            options = ["-F", str(products), "-framework", "Kit", "-Xcc", "-I" + str(ROOT / "Kit/lldb"),
                       "-Xcc", "-I" + str(ROOT / "Kit/plugins"), "-Xlinker", "-rpath", "-Xlinker", str(products)]
            for suite in ("LineChartDataTests", "IOServiceTests"):
                execute(TESTS / (suite + ".swift"), suite, [], options, app=True)
            execute(TESTS / "WidgetTests.swift", "WidgetPerformanceTests", [], options, app=True)
            execute(TESTS / "SamplingIntegrationTests.swift", "SamplingIntegrationTests", [],
                    options + ["-framework", "RAM", "-framework", "Sensors"], app=True)
        if not executed_tests:
            raise RuntimeError("No matching test suites")
        print(f"Passed {executed_tests} tests", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--products", type=Path)
    parser.add_argument("--only", help="Run comma-separated suites")
    args = parser.parse_args()
    run(args.products, args.only)
