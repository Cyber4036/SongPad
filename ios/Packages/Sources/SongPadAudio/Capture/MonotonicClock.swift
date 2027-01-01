import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Monotonic host clock in nanoseconds, aligned with `ProcessInfo.processInfo.systemUptime`.
public enum MonotonicClock: Sendable {
    public static func nowNanos() -> Int64 {
        #if canImport(Darwin)
        return Int64(bitPattern: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        #else
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC, &ts)
        return Int64(ts.tv_sec) * 1_000_000_000 + Int64(ts.tv_nsec)
        #endif
    }
}
