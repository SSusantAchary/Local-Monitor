#!/usr/bin/env python3
"""Live M2 host/process unit and lifecycle checks against macOS reference tools."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import time
from pathlib import Path
from typing import Any


def run(command: list[str]) -> str:
    return subprocess.check_output(command, text=True, stderr=subprocess.DEVNULL)


def probe(path: Path) -> dict[str, Any]:
    return json.loads(run([str(path)]))


def probe_sample(path: Path) -> dict[str, Any]:
    return json.loads(run([str(path), "--sample"]))


def sample_ioreport(seconds: float = 1.0) -> dict[str, float] | None:
    import ctypes

    try:
        cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
        io = ctypes.CDLL("/usr/lib/libIOReport.dylib")
    except OSError:
        return None

    cf.CFStringCreateWithCString.restype = ctypes.c_void_p
    cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
    cf.CFDictionaryGetValue.restype = ctypes.c_void_p
    cf.CFDictionaryGetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    cf.CFArrayGetCount.restype = ctypes.c_long
    cf.CFArrayGetCount.argtypes = [ctypes.c_void_p]
    cf.CFArrayGetValueAtIndex.restype = ctypes.c_void_p
    cf.CFArrayGetValueAtIndex.argtypes = [ctypes.c_void_p, ctypes.c_long]
    cf.CFStringGetCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
    io.IOReportCopyChannelsInGroup.restype = ctypes.c_void_p
    io.IOReportCopyChannelsInGroup.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint64, ctypes.c_uint64, ctypes.c_uint64]
    io.IOReportCreateSubscription.restype = ctypes.c_void_p
    io.IOReportCreateSubscription.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint64), ctypes.c_void_p]
    io.IOReportCreateSamples.restype = ctypes.c_void_p
    io.IOReportCreateSamples.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
    io.IOReportCreateSamplesDelta.restype = ctypes.c_void_p
    io.IOReportCreateSamplesDelta.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
    io.IOReportChannelGetChannelName.restype = ctypes.c_void_p
    io.IOReportChannelGetChannelName.argtypes = [ctypes.c_void_p]
    io.IOReportChannelGetUnitLabel.restype = ctypes.c_void_p
    io.IOReportChannelGetUnitLabel.argtypes = [ctypes.c_void_p]
    io.IOReportSimpleGetIntegerValue.restype = ctypes.c_int64
    io.IOReportSimpleGetIntegerValue.argtypes = [ctypes.c_void_p, ctypes.c_int32]

    def cfstr(value: str) -> int:
        return cf.CFStringCreateWithCString(None, value.encode(), 0x08000100)

    def tostr(pointer: int) -> str:
        if not pointer:
            return ""
        buffer = ctypes.create_string_buffer(256)
        if cf.CFStringGetCString(pointer, buffer, 256, 0x08000100):
            return buffer.value.decode()
        return ""

    def sample(group: str) -> dict[str, tuple[int, str]]:
        channels = io.IOReportCopyChannelsInGroup(cfstr(group), None, 0, 0, 0)
        if not channels:
            return {}
        subscribed = ctypes.c_void_p()
        channel_id = ctypes.c_uint64()
        subscription = io.IOReportCreateSubscription(
            None, channels, ctypes.byref(subscribed), ctypes.byref(channel_id), None
        )
        if not subscription:
            return {}
        first = io.IOReportCreateSamples(subscription, subscribed, None)
        time.sleep(seconds)
        second = io.IOReportCreateSamples(subscription, subscribed, None)
        delta = io.IOReportCreateSamplesDelta(first, second, None)
        if not delta:
            return {}
        array = cf.CFDictionaryGetValue(delta, cfstr("IOReportChannels"))
        result: dict[str, tuple[int, str]] = {}
        for index in range(cf.CFArrayGetCount(array)):
            channel = cf.CFArrayGetValueAtIndex(array, index)
            name = tostr(io.IOReportChannelGetChannelName(channel))
            unit = tostr(io.IOReportChannelGetUnitLabel(channel))
            result[name] = (io.IOReportSimpleGetIntegerValue(channel, 0), unit)
        return result

    energy = sample("Energy Model")
    memory = sample("AMC Stats")
    if not energy or not memory:
        return None

    def watts(name: str) -> float:
        value, unit = energy.get(name, (0, ""))
        divisor = {"mJ": 1e3, "uJ": 1e6, "nJ": 1e9, "J": 1.0}.get(unit)
        return value / divisor / seconds if divisor else 0.0

    cpu = watts("CPU Energy")
    gpu = watts("GPU Energy")
    ane = watts("ANE")
    dram = watts("DRAM")
    bandwidth = memory.get("DCS", (0, "B"))[0] / seconds / 1e9
    return {
        "soc_power_watts": cpu + gpu + ane + dram,
        "cpu_power_watts": cpu,
        "gpu_power_watts": gpu,
        "ane_power_watts": ane,
        "dram_power_watts": dram,
        "memory_bandwidth_gbps": bandwidth,
    }


def check(condition: bool, message: str, failures: list[str]) -> None:
    if not condition:
        failures.append(message)


def parse_swap_used(text: str) -> int | None:
    match = re.search(r"used\s*=\s*([0-9.]+)([KMG]?)", text)
    if not match:
        return None
    value = float(match.group(1))
    unit = match.group(2)
    multiplier = {"": 1, "K": 1024, "M": 1024**2, "G": 1024**3}[unit]
    return int(value * multiplier)


def parse_vm_stat(text: str) -> dict[str, int] | None:
    page_match = re.search(r"page size of (\d+) bytes", text)
    if not page_match:
        return None
    page_size = int(page_match.group(1))
    fields = {
        "anonymous": r"Anonymous pages:\s+(\d+)",
        "purgeable": r"Pages purgeable:\s+(\d+)",
        "wired": r"Pages wired down:\s+(\d+)",
        "compressor": r"Pages occupied by compressor:\s+(\d+)",
        "file_backed": r"File-backed pages:\s+(\d+)",
        "free": r"Pages free:\s+(\d+)",
        "speculative": r"Pages speculative:\s+(\d+)",
    }
    pages: dict[str, int] = {}
    for name, pattern in fields.items():
        match = re.search(pattern, text)
        if not match:
            return None
        pages[name] = int(match.group(1))
    total_memory = int(run(["sysctl", "-n", "hw.memsize"]).strip())
    reclaimable = (pages["free"] + pages["speculative"] + pages["file_backed"]) * page_size
    return {
        "app_bytes": (pages["anonymous"] - pages["purgeable"]) * page_size,
        "wired_bytes": pages["wired"] * page_size,
        "compressed_bytes": pages["compressor"] * page_size,
        "memory_used_bytes": max(0, total_memory - reclaimable),
        "cached_bytes": (pages["file_backed"] + pages["purgeable"]) * page_size,
    }


def parse_ioreg_gpu(text: str) -> dict[str, float] | None:
    match = re.search(r'"PerformanceStatistics" = \{([^}]*)\}', text)
    if not match:
        return None
    body = match.group(1)
    result: dict[str, float] = {}
    for key, name in (
        ("Device Utilization %", "utilization"),
        ("Alloc system memory", "allocated"),
        ("In use system memory", "in_use"),
    ):
        field = re.search(r'"' + re.escape(key) + r'"=(\d+)', body)
        if field:
            result[name] = float(field.group(1))
    return result or None


def parse_df(text: str) -> tuple[int, int] | None:
    lines = [line for line in text.splitlines() if line.strip()]
    if len(lines) < 2:
        return None
    fields = lines[1].split()
    if len(fields) < 4:
        return None
    return int(fields[1]) * 1024, int(fields[3]) * 1024


def parse_netstat(text: str) -> tuple[int, int]:
    rx = 0
    tx = 0
    for line in text.splitlines():
        fields = line.split()
        if len(fields) < 10:
            continue
        if not fields[0].startswith("en") or not fields[2].startswith("<Link#"):
            continue
        rx += int(fields[6])
        tx += int(fields[9])
    return rx, tx


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--probe",
        default=str(Path(__file__).resolve().parents[1] / ".build/release/LocalMonitorProbe"),
    )
    args = parser.parse_args()
    probe_path = Path(args.probe)
    failures: list[str] = []
    report: dict[str, Any] = {}

    first = probe(probe_path)
    host = first["host"]
    disk = first["disk"]
    processes = first["processes"]
    report["host"] = host
    report["disk"] = disk
    report["process_count"] = len(processes)

    # Swap occupancy and memory pressure against sysctl.
    swap_text = run(["sysctl", "-n", "vm.swapusage"])
    swap_used = parse_swap_used(swap_text)
    report["reference_swap_used_bytes"] = swap_used
    if swap_used is not None:
        check(abs(host["swap_used_bytes"] - swap_used) <= max(64 * 1024**2, swap_used * 0.1),
              "swap used differs from sysctl vm.swapusage", failures)
    pressure = int(run(["sysctl", "-n", "kern.memorystatus_vm_pressure_level"]).strip())
    report["reference_memory_pressure_level"] = pressure
    check(host["memory_pressure_level"] == pressure,
          "memory pressure level differs from sysctl", failures)

    # Activity Monitor memory breakdown against vm_stat.
    vm = parse_vm_stat(run(["vm_stat"]))
    report["reference_vm_stat"] = vm
    if vm:
        for key in ("app_bytes", "wired_bytes", "compressed_bytes",
                    "memory_used_bytes", "cached_bytes"):
            reference = vm[key]
            tolerance = max(512 * 1024**2, reference * 0.1)
            check(abs(host[key] - reference) <= tolerance,
                  f"{key} differs from vm_stat reference", failures)

    # Disk capacity against df.
    df = parse_df(run(["df", "-k", "/"]))
    report["reference_df"] = {"total_bytes": df[0], "available_bytes": df[1]} if df else None
    if df:
        total, available = df
        check(abs(disk["total_bytes"] - total) <= max(1024**3, total * 0.01),
              "disk total differs from df", failures)
        check(abs(disk["available_bytes"] - available) <= max(2 * 1024**3, available * 0.05),
              "disk available differs from df", failures)

    # Network cumulative counters against netstat -ib physical en* interfaces.
    net_rx, net_tx = parse_netstat(run(["netstat", "-ib"]))
    report["reference_netstat"] = {"physical_rx_bytes": net_rx, "physical_tx_bytes": net_tx}
    check(abs(host["net_physical_rx_bytes"] - net_rx) <= max(1024**2, net_rx * 0.05),
          "physical RX bytes differ from netstat -ib", failures)
    check(abs(host["net_physical_tx_bytes"] - net_tx) <= max(1024**2, net_tx * 0.05),
          "physical TX bytes differ from netstat -ib", failures)

    # GPU activity and memory against IOAccelerator PerformanceStatistics.
    gpu = parse_ioreg_gpu(run(["ioreg", "-r", "-d", "1", "-c", "IOAccelerator"]))
    report["reference_ioreg_gpu"] = gpu
    if gpu:
        check(host["gpu_available"], "GPU statistics were not reported as available", failures)
        check(abs(host["gpu_utilization_percent"] - gpu["utilization"]) <= 25,
              "GPU utilization differs from IOAccelerator", failures)
        for key, ref_key, fraction in (
            ("gpu_allocated_bytes", "allocated", 0.1),
            ("gpu_in_use_bytes", "in_use", 0.5),
        ):
            if ref_key in gpu:
                reference = gpu[ref_key]
                check(abs(host[key] - reference) <= max(256 * 1024**2, reference * fraction),
                      f"{key} differs from IOAccelerator", failures)

    # Power and memory bandwidth against IOReport.
    sampled = probe_sample(probe_path)["host"]
    reference_power = sample_ioreport()
    report["reference_ioreport_power_bandwidth"] = reference_power
    if reference_power:
        check(sampled["power_available"], "power was not reported as available", failures)
        check(sampled["bandwidth_available"], "bandwidth was not reported as available", failures)
        check(abs(sampled["soc_power_watts"] - reference_power["soc_power_watts"])
              <= max(0.5, reference_power["soc_power_watts"] * 0.3),
              "SoC power differs from IOReport", failures)
        check(abs(sampled["memory_bandwidth_gbps"] - reference_power["memory_bandwidth_gbps"])
              <= max(2.0, reference_power["memory_bandwidth_gbps"] * 0.3),
              "memory bandwidth differs from IOReport", failures)

    # Process resident memory against ps RSS for a few processes.
    by_pid = {row["pid"]: row for row in processes}
    checked = 0
    for pid in list(by_pid)[:8]:
        row = by_pid[pid]
        if not row["memory_available"]:
            continue
        try:
            rss_kb = int(run(["ps", "-o", "rss=", "-p", str(pid)]).strip())
        except (subprocess.CalledProcessError, ValueError):
            continue
        rss_bytes = rss_kb * 1024
        if rss_bytes == 0:
            continue
        checked += 1
        check(abs(row["resident_bytes"] - rss_bytes) <= max(8 * 1024**2, rss_bytes * 0.25),
              f"process {pid} resident bytes differ from ps RSS", failures)
    report["process_rss_checked"] = checked
    check(checked > 0, "no process RSS values were comparable with ps", failures)

    # Measured zero is present and distinct from unavailable.
    measured_zero = any(
        row["disk_io_available"] and row["disk_read_bytes"] == 0 and row["disk_write_bytes"] == 0
        for row in processes
    )
    report["measured_zero_disk_io_rows"] = measured_zero
    check(measured_zero, "no measured-zero disk I/O process row was observed", failures)

    # Process exit: a short-lived process must disappear.
    sleeper = subprocess.Popen(["/bin/sleep", "0.4"])
    try:
        before_exit = probe(probe_path)
        check(any(row["pid"] == sleeper.pid for row in before_exit["processes"]),
              "short-lived process was not observed before exit", failures)
        sleeper.wait(timeout=5)
        time.sleep(0.15)
        after_exit = probe(probe_path)
        check(not any(row["pid"] == sleeper.pid for row in after_exit["processes"]),
              "exited process remained in the process list", failures)
    finally:
        if sleeper.poll() is None:
            sleeper.kill()

    # CPU load: compare our delta CPU time with ps %cpu for a busy process.
    burner = subprocess.Popen(["/usr/bin/yes"], stdout=subprocess.DEVNULL)
    try:
        time.sleep(0.2)
        start_probe = probe(probe_path)
        start_time = time.monotonic()
        start_row = next((row for row in start_probe["processes"] if row["pid"] == burner.pid), None)
        time.sleep(0.8)
        end_probe = probe(probe_path)
        elapsed = time.monotonic() - start_time
        end_row = next((row for row in end_probe["processes"] if row["pid"] == burner.pid), None)
        check(start_row is not None and end_row is not None,
              "CPU burner process was not observed", failures)
        if start_row and end_row:
            cpu_percent = (end_row["cpu_time_ns"] - start_row["cpu_time_ns"]) / 1e9 / elapsed * 100
            ps_cpu = float(run(["ps", "-o", "%cpu=", "-p", str(burner.pid)]).strip())
            report["cpu_burner"] = {
                "computed_percent": cpu_percent,
                "ps_percent": ps_cpu,
                "elapsed_seconds": elapsed,
            }
            check(cpu_percent > 20, "CPU burner computed percent is too low", failures)
            check(abs(cpu_percent - ps_cpu) <= max(30, ps_cpu * 0.5),
                  "CPU burner percent differs from ps %cpu", failures)
        burner.terminate()
        burner.wait(timeout=5)
        time.sleep(0.15)
        after_burner = probe(probe_path)
        check(not any(row["pid"] == burner.pid for row in after_burner["processes"]),
              "terminated CPU burner remained in the process list", failures)
    finally:
        if burner.poll() is None:
            burner.kill()

    report["failures"] = failures
    print(json.dumps(report, indent=2))
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
