import Foundation

public enum TelemetryProbe {
    /// Single-roundtrip POSIX shell probe that detects macOS vs Linux automatically
    /// and prints structured telemetry for CPU, RAM, Battery/AC, temperature, and top processes.
    public static let remoteScript: String = #"""
LC_ALL=C
export LC_ALL
os=$(uname -s 2>/dev/null || echo Unknown)
echo "===META==="
echo "OS=$os"
if [ "$os" = "Darwin" ]; then
  echo "VER=$(sw_vers -productVersion 2>/dev/null || uname -r)"
  echo "CORES=$(sysctl -n hw.ncpu 2>/dev/null || echo 1)"
  echo "LOAD=$(sysctl -n vm.loadavg 2>/dev/null)"
  echo "BOOT=$(sysctl -n kern.boottime 2>/dev/null)"
  echo "NOW=$(date +%s)"
  echo "===CPU==="
  ps -A -o %cpu= 2>/dev/null | awk '{s+=$1} END {printf "SUM=%.2f\n", s+0}'
  echo "===MEM==="
  echo "TOTAL=$(sysctl -n hw.memsize 2>/dev/null || echo 0)"
  vm_stat 2>/dev/null
  echo "===BATT==="
  pmset -g batt 2>/dev/null
  echo "===TEMP==="
  # Apple Silicon die sensors via the HID event system: no sudo or installed helper needed.
  # stdin is detached because this script itself is piped to sh; alarm stops a stuck helper
  # from failing the whole probe.
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then
    perl -e 'alarm 2; exec @ARGV' /usr/bin/osascript -l JavaScript -e '
      ObjC.import("Foundation"); ObjC.import("IOKit");
      ObjC.bindFunction("IOHIDEventSystemClientCreate", ["id", ["void*"]]);
      ObjC.bindFunction("IOHIDEventSystemClientSetMatching", ["int", ["id", "id"]]);
      ObjC.bindFunction("IOHIDEventSystemClientCopyServices", ["id", ["id"]]);
      ObjC.bindFunction("IOHIDServiceClientCopyProperty", ["id", ["id", "id"]]);
      ObjC.bindFunction("IOHIDServiceClientCopyEvent", ["id", ["id", "int64", "int", "int64"]]);
      ObjC.bindFunction("IOHIDEventGetFloatValue", ["double", ["id", "int"]]);
      var client = $.IOHIDEventSystemClientCreate(null);
      $.IOHIDEventSystemClientSetMatching(client, $({PrimaryUsagePage: 0xff00, PrimaryUsage: 5}));
      var services = $.IOHIDEventSystemClientCopyServices(client), out = [];
      for (var i = 0; i < services.count; i++) {
        var service = services.objectAtIndex(i);
        var name = String(ObjC.unwrap($.IOHIDServiceClientCopyProperty(service, $("Product"))));
        if (!/tdie|[pe]ACC/.test(name)) continue;
        var event = $.IOHIDServiceClientCopyEvent(service, 15, 0, 0);
        if (event.isNil()) continue;
        out.push("HID|" + name + "||" + Math.round($.IOHIDEventGetFloatValue(event, 15 << 16) * 1000));
      }
      out.join("\n");
    ' </dev/null 2>/dev/null
  fi
  echo "===PROCS==="
  ps -axo pid=,pcpu=,rss=,comm= 2>/dev/null | awk '{
    pid=$1; cpu=$2+0; rss=$3+0;
    $1=""; $2=""; $3="";
    sub(/^[ \t]+/, "");
    n=split($0, parts, "/");
    name=parts[n];
    if (name == "") name=$0;
    printf "%s\t%.1f\t%d\t%s\n", pid, cpu, rss, name
  }' | sort -t "$(printf '\t')" -k2,2nr | head -n 25
  echo "===PROCS_MEM==="
  ps -axo pid=,pcpu=,rss=,comm= 2>/dev/null | awk '{
    pid=$1; cpu=$2+0; rss=$3+0;
    $1=""; $2=""; $3="";
    sub(/^[ \t]+/, "");
    n=split($0, parts, "/");
    name=parts[n];
    if (name == "") name=$0;
    printf "%s\t%.1f\t%d\t%s\n", pid, cpu, rss, name
  }' | sort -t "$(printf '\t')" -k3,3nr | head -n 25
else
  if [ -r /etc/os-release ]; then
    ver=$(awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2; exit}' /etc/os-release)
  else
    ver=$(uname -r)
  fi
  echo "VER=$ver"
  echo "CORES=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
  echo "LOAD=$(cat /proc/loadavg 2>/dev/null)"
  echo "UPTIME=$(cat /proc/uptime 2>/dev/null)"
  echo "===CPU==="
  head -n 1 /proc/stat 2>/dev/null
  ps -eo pcpu= 2>/dev/null | awk '{s+=$1} END {printf "SUM=%.2f\n", s+0}'
  echo "===MEM==="
  grep -E '^(MemTotal|MemAvailable|MemFree|Buffers|Cached):' /proc/meminfo 2>/dev/null
  echo "===BATT==="
  found=0
  for b in /sys/class/power_supply/BAT* /sys/class/power_supply/macsmc-battery; do
    if [ -d "$b" ] && [ -r "$b/capacity" ]; then
      found=1
      cap=$(cat "$b/capacity" 2>/dev/null)
      st=$(cat "$b/status" 2>/dev/null)
      en=$(cat "$b/energy_now" 2>/dev/null || cat "$b/charge_now" 2>/dev/null || echo "")
      pw=$(cat "$b/power_now" 2>/dev/null || cat "$b/current_now" 2>/dev/null || echo "")
      echo "LINUX_BATT=$cap|$st|$en|$pw"
      break
    fi
  done
  if [ "$found" -eq 0 ]; then
    echo "AC_ONLY"
  fi
  echo "===TEMP==="
  for h in /sys/class/hwmon/hwmon*; do
    n=""; { read -r n < "$h/name"; } 2>/dev/null
    case "$n" in
      coretemp|k10temp|k8temp|zenpower|cpu*|soc*)
        for f in "$h"/temp*_input; do
          v=""; { read -r v < "$f"; } 2>/dev/null
          l=""; { read -r l < "${f%_input}_label"; } 2>/dev/null
          [ -n "$v" ] && echo "HWMON|$n|$l|$v"
        done ;;
    esac
  done
  for z in /sys/class/thermal/thermal_zone*; do
    n=""; { read -r n < "$z/type"; } 2>/dev/null
    case "$n" in
      x86_pkg_temp|*cpu*|*CPU*|*soc*|*SOC*|acpitz)
        v=""; { read -r v < "$z/temp"; } 2>/dev/null
        [ -n "$v" ] && echo "ZONE|$n||$v" ;;
    esac
  done
  echo "===PROCS==="
  ps -eo pid=,pcpu=,rss=,comm= 2>/dev/null | awk '{
    pid=$1; cpu=$2+0; rss=$3+0;
    $1=""; $2=""; $3="";
    sub(/^[ \t]+/, "");
    printf "%s\t%.1f\t%d\t%s\n", pid, cpu, rss, $0
  }' | sort -t "$(printf '\t')" -k2,2nr | head -n 25
  echo "===PROCS_MEM==="
  ps -eo pid=,pcpu=,rss=,comm= 2>/dev/null | awk '{
    pid=$1; cpu=$2+0; rss=$3+0;
    $1=""; $2=""; $3="";
    sub(/^[ \t]+/, "");
    printf "%s\t%.1f\t%d\t%s\n", pid, cpu, rss, $0
  }' | sort -t "$(printf '\t')" -k3,3nr | head -n 25
fi
"""#
}

public enum TelemetryParseError: Error, LocalizedError, Equatable {
    case emptyOutput
    case unrecognizedFormat

    public var errorDescription: String? {
        switch self {
        case .emptyOutput: return "empty ssh output"
        case .unrecognizedFormat: return "unrecognized telemetry output"
        }
    }
}

public struct ParsedTelemetry: Sendable, Equatable {
    public let telemetry: MachineTelemetry
    public let cpuSample: CPUSample?

    public init(telemetry: MachineTelemetry, cpuSample: CPUSample?) {
        self.telemetry = telemetry
        self.cpuSample = cpuSample
    }
}

public enum TelemetryParser {
    public static func parse(
        rawOutput: String,
        latencyMs: Int,
        previousCPUSample: CPUSample? = nil,
        now: Date = Date()
    ) throws -> ParsedTelemetry {
        let trimmed = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TelemetryParseError.emptyOutput }

        let sections = splitSections(trimmed)
        guard let metaLines = sections["META"], !metaLines.isEmpty else {
            throw TelemetryParseError.unrecognizedFormat
        }

        let meta = parseKeyValues(metaLines)
        let osRaw = meta["OS"] ?? ""
        let os: MachineOS
        if osRaw.caseInsensitiveCompare("Darwin") == .orderedSame {
            os = .macOS
        } else if osRaw.caseInsensitiveCompare("Linux") == .orderedSame {
            os = .linux
        } else {
            os = .unknown
        }

        let versionRaw = meta["VER"] ?? osRaw
        let osVersion: String
        if os == .macOS, !versionRaw.isEmpty, !versionRaw.lowercased().hasPrefix("macos") {
            osVersion = "macOS \(versionRaw)"
        } else {
            osVersion = versionRaw.isEmpty ? "Unknown OS" : versionRaw
        }

        let coreCount = Int(meta["CORES"] ?? "")
        let loadAverage = parseLoadAverage(meta["LOAD"])
        let uptime: String?
        if os == .macOS {
            uptime = parseDarwinUptime(bootLine: meta["BOOT"], nowEpoch: meta["NOW"])
        } else {
            uptime = parseLinuxUptime(meta["UPTIME"])
        }

        let (cpuPercent, cpuSample) = parseCPU(
            lines: sections["CPU"] ?? [],
            coreCount: coreCount ?? 1,
            previousSample: previousCPUSample
        )

        let (memUsed, memTotal): (UInt64, UInt64)
        if os == .macOS {
            (memUsed, memTotal) = parseDarwinMemory(sections["MEM"] ?? [])
        } else {
            (memUsed, memTotal) = parseLinuxMemory(sections["MEM"] ?? [])
        }

        let power: PowerState
        if os == .macOS {
            power = parseDarwinBattery(sections["BATT"] ?? [])
        } else {
            power = parseLinuxBattery(sections["BATT"] ?? [])
        }

        let processes = parseProcesses(
            cpuLines: sections["PROCS"] ?? [],
            memLines: sections["PROCS_MEM"] ?? []
        )

        let telemetry = MachineTelemetry(
            os: os,
            osVersion: osVersion,
            uptime: uptime,
            loadAverage: loadAverage,
            coreCount: coreCount,
            cpuPercent: cpuPercent,
            memoryUsedBytes: memUsed,
            memoryTotalBytes: memTotal,
            power: power,
            temperatureCelsius: parseTemperature(sections["TEMP"] ?? []),
            processes: processes,
            latencyMs: latencyMs,
            collectedAt: now
        )
        return ParsedTelemetry(telemetry: telemetry, cpuSample: cpuSample)
    }

    // MARK: - Section Splitting

    private static func splitSections(_ text: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        var currentKey: String?

        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("===") && trimmed.hasSuffix("===") && trimmed.count > 6 {
                let start = trimmed.index(trimmed.startIndex, offsetBy: 3)
                let end = trimmed.index(trimmed.endIndex, offsetBy: -3)
                currentKey = String(trimmed[start..<end])
                result[currentKey!, default: []] = result[currentKey!, default: []]
            } else if let key = currentKey, !line.trimmingCharacters(in: .whitespaces).isEmpty {
                result[key, default: []].append(line)
            }
        }
        return result
    }

    private static func parseKeyValues(_ lines: [String]) -> [String: String] {
        var dict: [String: String] = [:]
        for line in lines {
            guard let idx = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<idx]).trimmingCharacters(in: .whitespaces)
            let val = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            dict[key] = val
        }
        return dict
    }

    // MARK: - Meta

    private static func parseLoadAverage(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .trimmingCharacters(in: .whitespaces)
        let parts = cleaned.split(whereSeparator: { $0.isWhitespace })
        guard let first = parts.first, let val = Double(first) else { return nil }
        return String(format: "%.1f", val)
    }

    private static func parseDarwinUptime(bootLine: String?, nowEpoch: String?) -> String? {
        guard let bootLine, let nowStr = nowEpoch, let nowSec = Double(nowStr) else { return nil }
        guard let secRange = bootLine.range(of: "sec = ") else { return nil }
        let remainder = bootLine[secRange.upperBound...]
        let digits = remainder.prefix(while: { $0.isNumber })
        guard let bootSec = Double(digits), nowSec >= bootSec else { return nil }
        return formatDuration(seconds: Int(nowSec - bootSec))
    }

    private static func parseLinuxUptime(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard let first = raw.split(whereSeparator: { $0.isWhitespace }).first,
              let seconds = Double(first) else {
            return nil
        }
        return formatDuration(seconds: Int(seconds))
    }

    public static func formatDuration(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let days = clamped / 86_400
        let hours = (clamped % 86_400) / 3_600
        let mins = (clamped % 3_600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(mins)m"
        } else {
            return "\(max(1, mins))m"
        }
    }

    // MARK: - CPU

    private static func parseCPU(
        lines: [String],
        coreCount: Int,
        previousSample: CPUSample?
    ) -> (Double, CPUSample?) {
        var newSample: CPUSample?
        var sumCPU: Double?

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("cpu ") {
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).dropFirst().compactMap { UInt64($0) }
                if parts.count >= 4 {
                    let idle = parts[3] + (parts.count > 4 ? parts[4] : 0)
                    let total = parts.reduce(0, +)
                    let active = total >= idle ? total - idle : 0
                    newSample = CPUSample(activeTicks: active, totalTicks: total)
                }
            } else if trimmed.hasPrefix("SUM=") {
                sumCPU = Double(trimmed.dropFirst(4))
            }
        }

        if let newSample, let previousSample, let delta = newSample.usagePercent(previous: previousSample) {
            return (delta, newSample)
        }

        let cores = max(1, coreCount)
        let fallback = min(100.0, max(0.0, (sumCPU ?? 0.0) / Double(cores)))
        return (fallback, newSample)
    }

    // MARK: - Memory

    private static func parseDarwinMemory(_ lines: [String]) -> (UInt64, UInt64) {
        var totalBytes: UInt64 = 0
        var pageSize: UInt64 = 16_384
        var pagesActive: UInt64 = 0
        var pagesWired: UInt64 = 0
        var pagesCompressed: UInt64 = 0

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("TOTAL=") {
                totalBytes = UInt64(trimmed.dropFirst(6)) ?? 0
            } else if trimmed.contains("page size of") {
                if let range = trimmed.range(of: "page size of ") {
                    let numStr = trimmed[range.upperBound...].prefix(while: { $0.isNumber })
                    if let parsed = UInt64(numStr), parsed > 0 {
                        pageSize = parsed
                    }
                }
            } else if trimmed.hasPrefix("Pages active:") {
                pagesActive = extractTrailingUInt64(trimmed)
            } else if trimmed.hasPrefix("Pages wired down:") {
                pagesWired = extractTrailingUInt64(trimmed)
            } else if trimmed.hasPrefix("Pages occupied by compressor:") {
                pagesCompressed = extractTrailingUInt64(trimmed)
            }
        }

        let usedBytes = (pagesActive + pagesWired + pagesCompressed) * pageSize
        return (min(usedBytes, totalBytes > 0 ? totalBytes : usedBytes), totalBytes)
    }

    private static func parseLinuxMemory(_ lines: [String]) -> (UInt64, UInt64) {
        var memTotalKB: UInt64 = 0
        var memAvailableKB: UInt64?
        var memFreeKB: UInt64 = 0
        var buffersKB: UInt64 = 0
        var cachedKB: UInt64 = 0

        for line in lines {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2, let kb = UInt64(parts[1]) else { continue }
            switch parts[0] {
            case "MemTotal:": memTotalKB = kb
            case "MemAvailable:": memAvailableKB = kb
            case "MemFree:": memFreeKB = kb
            case "Buffers:": buffersKB = kb
            case "Cached:": cachedKB = kb
            default: break
            }
        }

        let availKB = memAvailableKB ?? (memFreeKB + buffersKB + cachedKB)
        let usedKB = memTotalKB >= availKB ? (memTotalKB - availKB) : 0
        return (usedKB * 1024, memTotalKB * 1024)
    }

    private static func extractTrailingUInt64(_ line: String) -> UInt64 {
        guard let colon = line.firstIndex(of: ":") else { return 0 }
        let after = line[line.index(after: colon)...]
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        return UInt64(after) ?? 0
    }

    // MARK: - Battery

    private static func parseDarwinBattery(_ lines: [String]) -> PowerState {
        for line in lines {
            guard line.contains("InternalBattery") else { continue }
            guard let pctMatch = line.range(of: #"\d+%"#, options: .regularExpression) else { continue }
            let pctStr = line[pctMatch].dropLast()
            guard let percent = Int(pctStr) else { continue }

            let lower = line.lowercased()
            let isCharging = (lower.contains("charging") && !lower.contains("discharging") && !lower.contains("not charging"))
                || lower.contains("charged")

            var remaining: String?
            if let timeRange = line.range(of: #"\d+:\d+"#, options: .regularExpression) {
                let comps = line[timeRange].split(separator: ":")
                if comps.count == 2, let h = Int(comps[0]), let m = Int(comps[1]), (h > 0 || m > 0) {
                    if h > 0 {
                        remaining = isCharging ? "\(h)h \(m)m to full" : "\(h)h \(m)m left"
                    } else {
                        remaining = isCharging ? "\(m)m to full" : "\(m)m left"
                    }
                }
            } else if lower.contains("charged") {
                remaining = "charged"
            }

            return .battery(percent: min(100, max(0, percent)), isCharging: isCharging, timeRemaining: remaining)
        }
        return .acOnly
    }

    private static func parseLinuxBattery(_ lines: [String]) -> PowerState {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("LINUX_BATT=") else { continue }
            let payload = String(trimmed.dropFirst("LINUX_BATT=".count))
            let parts = payload.components(separatedBy: "|")
            guard let percent = Int(parts.first?.trimmingCharacters(in: .whitespaces) ?? "") else {
                continue
            }
            let status = (parts.count > 1 ? parts[1] : "").trimmingCharacters(in: .whitespaces).lowercased()
            let isCharging = status == "charging" || status == "full"

            var remaining: String?
            if status == "full" {
                remaining = "charged"
            } else if parts.count >= 4,
                      let energy = Double(parts[2].trimmingCharacters(in: .whitespaces)),
                      let power = Double(parts[3].trimmingCharacters(in: .whitespaces)),
                      power > 0, !isCharging {
                let hoursFloat = energy / power
                let totalMinutes = Int(hoursFloat * 60.0)
                if totalMinutes > 0 && totalMinutes < 60 * 48 {
                    let h = totalMinutes / 60
                    let m = totalMinutes % 60
                    remaining = h > 0 ? "\(h)h \(m)m left" : "\(m)m left"
                }
            }

            return .battery(percent: min(100, max(0, percent)), isCharging: isCharging, timeRemaining: remaining)
        }
        return .acOnly
    }

    // MARK: - Temperature

    /// Hottest CPU/SoC sensor in °C, or `nil` when the host exposes none (VMs, Intel Macs).
    /// Lines are `SOURCE|sensor|label|millidegrees`.
    private static func parseTemperature(_ lines: [String]) -> Double? {
        let readings = lines.compactMap { line -> (source: String, sensor: String, label: String, celsius: Double)? in
            let parts = line.trimmingCharacters(in: .whitespaces).components(separatedBy: "|")
            guard parts.count == 4, let milli = Double(parts[3]) else { return nil }
            let celsius = milli / 1000.0
            // Disconnected or sleeping sensors report 0, negative, or absurd values
            guard celsius > 0, celsius < 130 else { return nil }
            return (parts[0], parts[1], parts[2], celsius)
        }

        // Some AMD chips add a fixed offset to Tctl; Tdie is the real temperature when present
        let hasTdie = readings.contains { $0.label == "Tdie" }
        let direct = readings.filter { $0.source != "ZONE" && !(hasTdie && $0.label == "Tctl") }
        let zones = readings.filter { $0.source == "ZONE" && $0.sensor != "acpitz" }

        // Prefer real CPU sensors; the generic ACPI zone is only a last resort
        for group in [direct, zones, readings] {
            if let hottest = group.map(\.celsius).max() { return hottest }
        }
        return nil
    }

    // MARK: - Processes

    private static func parseProcesses(cpuLines: [String], memLines: [String]) -> [ProcessSnapshot] {
        var byPID: [Int: ProcessSnapshot] = [:]

        for line in cpuLines + memLines {
            let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
            guard parts.count == 4,
                  let pid = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                  let cpu = Double(parts[1].trimmingCharacters(in: .whitespaces)),
                  let rssKB = UInt64(parts[2].trimmingCharacters(in: .whitespaces)) else {
                continue
            }
            let name = String(parts[3]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            // Skip our own short-lived probe helper utilities so they don't pollute top processes
            if name == "ps" || name == "awk" || name == "sort" || name == "head" {
                continue
            }
            let snap = ProcessSnapshot(
                pid: pid,
                name: name,
                cpuPercent: max(0.0, cpu),
                memoryBytes: rssKB * 1024
            )
            if let existing = byPID[pid] {
                if snap.cpuPercent > existing.cpuPercent {
                    byPID[pid] = snap
                }
            } else {
                byPID[pid] = snap
            }
        }

        return byPID.values.sorted {
            if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
            return $0.memoryBytes > $1.memoryBytes
        }
    }
}
