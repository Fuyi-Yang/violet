import Darwin
import Foundation

// External sampler. Counters exclude WindowServer and other system processes.
func usage(_ pid: Int32) -> rusage_info_v6 {
    var info = rusage_info_v6()
    let result = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
        }
    }
    guard result == 0 else { perror("proc_pid_rusage"); exit(1) }
    return info
}

let seconds = UInt32(CommandLine.arguments[1])!
let pids = CommandLine.arguments.dropFirst(2).map { Int32($0)! }
var timebase = mach_timebase_info_data_t()
mach_timebase_info(&timebase)
let initial = pids.map(usage)
let start = mach_absolute_time()
sleep(seconds)
let duration = Double(mach_absolute_time() - start)
for (pid, before) in zip(pids, initial) {
    let after = usage(pid)
    let elapsed = duration * Double(timebase.numer) / Double(timebase.denom) / 1e9
    let cpu = Double(after.ri_user_time + after.ri_system_time - before.ri_user_time - before.ri_system_time)
    let energy = Double(after.ri_energy_nj - before.ri_energy_nj)
    print(String(format: "pid %d  %.2f s  CPU %.3f%%  footprint %.1f → %.1f MiB  peak %.1f MiB  RSS %.1f MiB  attributed %.3f mW  interrupt wakeups %.2f/s",
                 pid, elapsed, 100 * cpu / duration, Double(before.ri_phys_footprint)/1048576,
                 Double(after.ri_phys_footprint)/1048576, Double(after.ri_lifetime_max_phys_footprint)/1048576,
                 Double(after.ri_resident_size)/1048576, energy/elapsed/1e6,
                 Double(after.ri_interrupt_wkups - before.ri_interrupt_wkups)/elapsed))
}
