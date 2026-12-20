#include "HostCollector.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <net/if.h>
#include <net/if_mib.h>
#include <net/if_var.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/sysctl.h>

#include <chrono>
#include <mutex>
#include <string>
#include <vector>

namespace {

bool read_process_cpu_time(const rusage_info_v6 &usage, uint64_t &nanoseconds) {
    static const mach_timebase_info_data_t timebase = [] {
        mach_timebase_info_data_t info{};
        if (mach_timebase_info(&info) != KERN_SUCCESS) {
            return mach_timebase_info_data_t{};
        }
        return info;
    }();
    if (timebase.numer == 0 || timebase.denom == 0) {
        return false;
    }
    // libproc returns cumulative Mach time. Convert before crossing the nanosecond ABI.
    const auto ticks = static_cast<__uint128_t>(usage.ri_user_time) + usage.ri_system_time;
    const auto converted = ticks * timebase.numer / timebase.denom;
    if (converted > UINT64_MAX) {
        return false;
    }
    nanoseconds = static_cast<uint64_t>(converted);
    return true;
}

bool is_physical_interface(const char *name) {
    return strncmp(name, "en", 2) == 0 || strncmp(name, "eth", 3) == 0;
}

bool is_virtual_interface(const char *name) {
    static const char *const prefixes[] = {
        "utun", "ipsec", "ppp", "gif", "stf", "awdl", "llw",
        "bridge", "ap", "vmenet", "feth",
    };
    for (const char *prefix : prefixes) {
        if (strncmp(name, prefix, strlen(prefix)) == 0) {
            return true;
        }
    }
    return false;
}

void read_network_counters(LMHostSnapshot &snapshot) {
    struct if_nameindex *interfaces = if_nameindex();
    if (interfaces == nullptr) {
        return;
    }
    bool queried = false;
    for (struct if_nameindex *entry = interfaces;
         entry->if_index != 0 && entry->if_name != nullptr; ++entry) {
        const char *name = entry->if_name;
        const bool physical = is_physical_interface(name);
        const bool virtual_interface = is_virtual_interface(name);
        if (!physical && !virtual_interface) {
            continue;
        }
        int mib[6] = {CTL_NET, AF_LINK, 0, IFMIB_IFDATA, static_cast<int>(entry->if_index), IFDATA_GENERAL};
        struct ifmibdata data{};
        size_t length = sizeof(data);
        if (sysctl(mib, 6, &data, &length, nullptr, 0) != 0) {
            continue;
        }
        queried = true;
        const bool up = (data.ifmd_flags & IFF_UP) != 0;
        const bool loopback = (data.ifmd_flags & IFF_LOOPBACK) != 0;
        if (!up || loopback) {
            continue;
        }
        const uint64_t rx = data.ifmd_data.ifi_ibytes;
        const uint64_t tx = data.ifmd_data.ifi_obytes;
        if (physical) {
            snapshot.net_physical_rx_bytes += rx;
            snapshot.net_physical_tx_bytes += tx;
        } else {
            snapshot.net_virtual_rx_bytes += rx;
            snapshot.net_virtual_tx_bytes += tx;
        }
    }
    if_freenameindex(interfaces);
    snapshot.network_available = queried;
}

bool read_cf_number(CFDictionaryRef dictionary, CFStringRef key, double &out) {
    CFTypeRef value = CFDictionaryGetValue(dictionary, key);
    if (value == nullptr || CFGetTypeID(value) != CFNumberGetTypeID()) {
        return false;
    }
    return CFNumberGetValue(static_cast<CFNumberRef>(value), kCFNumberDoubleType, &out);
}

bool read_cf_u64(CFDictionaryRef dictionary, CFStringRef key, uint64_t &out) {
    CFTypeRef value = CFDictionaryGetValue(dictionary, key);
    if (value == nullptr || CFGetTypeID(value) != CFNumberGetTypeID()) {
        return false;
    }
    int64_t number = 0;
    if (!CFNumberGetValue(static_cast<CFNumberRef>(value), kCFNumberSInt64Type, &number)) {
        return false;
    }
    out = number > 0 ? uint64_t(number) : 0;
    return true;
}

void read_gpu(LMHostSnapshot &snapshot) {
    io_iterator_t iterator = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"),
                                     &iterator) != KERN_SUCCESS) {
        return;
    }
    io_registry_entry_t entry = 0;
    while ((entry = IOIteratorNext(iterator)) != 0) {
        CFMutableDictionaryRef properties = nullptr;
        if (IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS &&
            properties != nullptr) {
            CFTypeRef stats_value = CFDictionaryGetValue(properties, CFSTR("PerformanceStatistics"));
            if (stats_value != nullptr && CFGetTypeID(stats_value) == CFDictionaryGetTypeID()) {
                CFDictionaryRef stats = static_cast<CFDictionaryRef>(stats_value);
                double utilization = 0;
                if (read_cf_number(stats, CFSTR("Device Utilization %"), utilization)) {
                    snapshot.gpu_utilization_percent = utilization;
                    snapshot.gpu_available = true;
                }
                uint64_t allocated = 0;
                if (read_cf_u64(stats, CFSTR("Alloc system memory"), allocated)) {
                    snapshot.gpu_allocated_bytes = allocated;
                }
                uint64_t in_use = 0;
                if (read_cf_u64(stats, CFSTR("In use system memory"), in_use)) {
                    snapshot.gpu_in_use_bytes = in_use;
                }
            }
            CFRelease(properties);
        }
        IOObjectRelease(entry);
        if (snapshot.gpu_available) {
            break;
        }
    }
    IOObjectRelease(iterator);
}

struct IOReportAPI {
    void *library = nullptr;
    CFMutableDictionaryRef (*copy_channels_in_group)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t) = nullptr;
    void *(*create_subscription)(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t *, CFTypeRef) = nullptr;
    CFDictionaryRef (*create_samples)(void *, CFMutableDictionaryRef, CFTypeRef) = nullptr;
    CFDictionaryRef (*create_samples_delta)(CFDictionaryRef, CFDictionaryRef, CFTypeRef) = nullptr;
    CFStringRef (*channel_get_channel_name)(CFDictionaryRef) = nullptr;
    CFStringRef (*channel_get_unit_label)(CFDictionaryRef) = nullptr;
    int64_t (*simple_get_integer_value)(CFDictionaryRef, int32_t) = nullptr;
    bool loaded = false;
};

const IOReportAPI &io_report_api() {
    static const IOReportAPI api = [] {
        IOReportAPI result;
        result.library = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY);
        if (result.library == nullptr) {
            return result;
        }
        result.copy_channels_in_group = reinterpret_cast<decltype(result.copy_channels_in_group)>(
            dlsym(result.library, "IOReportCopyChannelsInGroup"));
        result.create_subscription = reinterpret_cast<decltype(result.create_subscription)>(
            dlsym(result.library, "IOReportCreateSubscription"));
        result.create_samples = reinterpret_cast<decltype(result.create_samples)>(
            dlsym(result.library, "IOReportCreateSamples"));
        result.create_samples_delta = reinterpret_cast<decltype(result.create_samples_delta)>(
            dlsym(result.library, "IOReportCreateSamplesDelta"));
        result.channel_get_channel_name = reinterpret_cast<decltype(result.channel_get_channel_name)>(
            dlsym(result.library, "IOReportChannelGetChannelName"));
        result.channel_get_unit_label = reinterpret_cast<decltype(result.channel_get_unit_label)>(
            dlsym(result.library, "IOReportChannelGetUnitLabel"));
        result.simple_get_integer_value = reinterpret_cast<decltype(result.simple_get_integer_value)>(
            dlsym(result.library, "IOReportSimpleGetIntegerValue"));
        result.loaded = result.copy_channels_in_group != nullptr &&
                        result.create_subscription != nullptr &&
                        result.create_samples != nullptr &&
                        result.create_samples_delta != nullptr &&
                        result.channel_get_channel_name != nullptr &&
                        result.channel_get_unit_label != nullptr &&
                        result.simple_get_integer_value != nullptr;
        return result;
    }();
    return api;
}

std::string cf_string(CFStringRef value) {
    if (value == nullptr) {
        return {};
    }
    char buffer[128];
    if (CFStringGetCString(value, buffer, sizeof(buffer), kCFStringEncodingUTF8)) {
        return std::string(buffer);
    }
    return {};
}

struct IOReportGroupState {
    void *subscription = nullptr;
    CFMutableDictionaryRef channels = nullptr;
    CFMutableDictionaryRef subscribed = nullptr;
    CFDictionaryRef previous_sample = nullptr;
    bool available = false;
};

struct IOReportSampler {
    std::mutex mutex;
    bool initialized = false;
    IOReportGroupState energy;
    IOReportGroupState memory;
    std::chrono::steady_clock::time_point previous_time;
    bool has_previous_time = false;
};

IOReportSampler &io_report_sampler() {
    static IOReportSampler sampler;
    return sampler;
}

bool subscribe_io_report_group(const IOReportAPI &api, const char *group_name, IOReportGroupState &state) {
    CFStringRef group = CFStringCreateWithCString(kCFAllocatorDefault, group_name, kCFStringEncodingUTF8);
    if (group == nullptr) {
        return false;
    }
    CFMutableDictionaryRef channels = api.copy_channels_in_group(group, nullptr, 0, 0, 0);
    CFRelease(group);
    if (channels == nullptr) {
        return false;
    }
    CFMutableDictionaryRef subscribed = nullptr;
    uint64_t channel_id = 0;
    void *subscription = api.create_subscription(nullptr, channels, &subscribed, &channel_id, nullptr);
    if (subscription == nullptr || subscribed == nullptr) {
        CFRelease(channels);
        if (subscribed != nullptr) {
            CFRelease(subscribed);
        }
        return false;
    }
    state.subscription = subscription;
    state.channels = channels;
    state.subscribed = subscribed;
    state.available = true;
    return true;
}

double energy_to_watts(int64_t value, const std::string &unit, double elapsed) {
    if (elapsed <= 0) {
        return 0;
    }
    double joules = 0;
    if (unit == "mJ") {
        joules = double(value) / 1e3;
    } else if (unit == "uJ") {
        joules = double(value) / 1e6;
    } else if (unit == "nJ") {
        joules = double(value) / 1e9;
    } else if (unit == "J") {
        joules = double(value);
    } else {
        return 0;
    }
    return joules / elapsed;
}

void parse_energy_delta(const IOReportAPI &api, CFDictionaryRef delta, double elapsed,
                        LMHostSnapshot &snapshot) {
    CFTypeRef channels_value = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
    if (channels_value == nullptr || CFGetTypeID(channels_value) != CFArrayGetTypeID()) {
        return;
    }
    CFArrayRef channels = static_cast<CFArrayRef>(channels_value);
    const CFIndex count = CFArrayGetCount(channels);
    bool cpu = false;
    bool gpu = false;
    bool ane = false;
    bool dram = false;
    for (CFIndex i = 0; i < count; ++i) {
        CFDictionaryRef channel = static_cast<CFDictionaryRef>(CFArrayGetValueAtIndex(channels, i));
        const std::string name = cf_string(api.channel_get_channel_name(channel));
        const std::string unit = cf_string(api.channel_get_unit_label(channel));
        const int64_t value = api.simple_get_integer_value(channel, 0);
        const double watts = energy_to_watts(value, unit, elapsed);
        if (name == "CPU Energy") {
            snapshot.cpu_power_watts = watts;
            cpu = true;
        } else if (name == "GPU Energy") {
            snapshot.gpu_power_watts = watts;
            gpu = true;
        } else if (name == "ANE") {
            snapshot.ane_power_watts = watts;
            ane = true;
        } else if (name == "DRAM") {
            snapshot.dram_power_watts = watts;
            dram = true;
        }
    }
    if (cpu || gpu || ane || dram) {
        snapshot.soc_power_watts = snapshot.cpu_power_watts + snapshot.gpu_power_watts +
                                   snapshot.ane_power_watts + snapshot.dram_power_watts;
        snapshot.power_available = true;
    }
}

void parse_memory_delta(const IOReportAPI &api, CFDictionaryRef delta, double elapsed,
                        LMHostSnapshot &snapshot) {
    CFTypeRef channels_value = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
    if (channels_value == nullptr || CFGetTypeID(channels_value) != CFArrayGetTypeID()) {
        return;
    }
    CFArrayRef channels = static_cast<CFArrayRef>(channels_value);
    const CFIndex count = CFArrayGetCount(channels);
    double read_bytes = 0;
    double write_bytes = 0;
    double total_bytes = 0;
    double gpu_bytes = 0;
    bool has_read = false;
    bool has_write = false;
    bool has_total = false;
    bool has_gpu = false;
    for (CFIndex i = 0; i < count; ++i) {
        CFDictionaryRef channel = static_cast<CFDictionaryRef>(CFArrayGetValueAtIndex(channels, i));
        const std::string name = cf_string(api.channel_get_channel_name(channel));
        const std::string unit = cf_string(api.channel_get_unit_label(channel));
        if (unit != "B") {
            continue;
        }
        const int64_t value = api.simple_get_integer_value(channel, 0);
        if (value <= 0) {
            continue;
        }
        if (name == "DCS") {
            total_bytes = double(value);
            has_total = true;
        } else if (name == "DCS RD") {
            read_bytes = double(value);
            has_read = true;
        } else if (name == "DCS WR") {
            write_bytes = double(value);
            has_write = true;
        } else if (name == "GFX DCS RD" || name == "GFX DCS WR") {
            gpu_bytes += double(value);
            has_gpu = true;
        }
    }
    if (has_total || has_read || has_write) {
        const double bytes = has_total ? total_bytes : read_bytes + write_bytes;
        snapshot.memory_bandwidth_gbps = bytes / elapsed / 1e9;
        snapshot.bandwidth_available = true;
    }
    if (has_gpu) {
        snapshot.gpu_bandwidth_gbps = gpu_bytes / elapsed / 1e9;
    }
}

void sample_io_report(LMHostSnapshot &snapshot) {
    const IOReportAPI &api = io_report_api();
    if (!api.loaded) {
        return;
    }
    IOReportSampler &sampler = io_report_sampler();
    std::lock_guard<std::mutex> lock(sampler.mutex);
    if (!sampler.initialized) {
        sampler.initialized = true;
        subscribe_io_report_group(api, "Energy Model", sampler.energy);
        subscribe_io_report_group(api, "AMC Stats", sampler.memory);
    }
    const auto now = std::chrono::steady_clock::now();
    double elapsed = 0;
    if (sampler.has_previous_time) {
        elapsed = std::chrono::duration<double>(now - sampler.previous_time).count();
    }
    sampler.previous_time = now;
    sampler.has_previous_time = true;

    auto sample_group = [&](IOReportGroupState &state, auto &&parse) {
        if (!state.available) {
            return;
        }
        CFDictionaryRef sample = api.create_samples(state.subscription, state.subscribed, nullptr);
        if (sample == nullptr) {
            return;
        }
        if (state.previous_sample != nullptr && elapsed > 0.05) {
            CFDictionaryRef delta = api.create_samples_delta(state.previous_sample, sample, nullptr);
            if (delta != nullptr) {
                parse(delta, elapsed);
                CFRelease(delta);
            }
        }
        if (state.previous_sample != nullptr) {
            CFRelease(state.previous_sample);
        }
        state.previous_sample = sample;
    };

    sample_group(sampler.energy, [&](CFDictionaryRef delta, double seconds) {
        parse_energy_delta(api, delta, seconds, snapshot);
    });
    sample_group(sampler.memory, [&](CFDictionaryRef delta, double seconds) {
        parse_memory_delta(api, delta, seconds, snapshot);
    });
}

}  // namespace

LMHostSnapshot lm_read_host(void) {
    LMHostSnapshot snapshot{};
    const mach_port_t host = mach_host_self();

    host_cpu_load_info_data_t cpu{};
    mach_msg_type_number_t cpu_count = HOST_CPU_LOAD_INFO_COUNT;
    if (host_statistics(host, HOST_CPU_LOAD_INFO,
                        reinterpret_cast<host_info_t>(&cpu), &cpu_count) == KERN_SUCCESS) {
        snapshot.cpu_busy_ticks = uint64_t(cpu.cpu_ticks[CPU_STATE_USER]) +
                                  cpu.cpu_ticks[CPU_STATE_SYSTEM] +
                                  cpu.cpu_ticks[CPU_STATE_NICE];
        snapshot.cpu_idle_ticks = cpu.cpu_ticks[CPU_STATE_IDLE];
        snapshot.cpu_available = true;
    }

    vm_statistics64_data_t vm{};
    vm_size_t page_size = 0;
    mach_msg_type_number_t vm_count = HOST_VM_INFO64_COUNT;
    if (host_page_size(host, &page_size) == KERN_SUCCESS &&
        host_statistics64(host, HOST_VM_INFO64,
                          reinterpret_cast<host_info64_t>(&vm), &vm_count) == KERN_SUCCESS) {
        const uint64_t internal_pages = uint64_t(vm.internal_page_count);
        const uint64_t purgeable_pages = uint64_t(vm.purgeable_count);
        const uint64_t external_pages = uint64_t(vm.external_page_count);
        const uint64_t wired_pages = uint64_t(vm.wire_count);
        const uint64_t compressor_pages = uint64_t(vm.compressor_page_count);
        const uint64_t free_pages = uint64_t(vm.free_count);
        const uint64_t speculative_pages = uint64_t(vm.speculative_count);
        snapshot.wired_bytes = wired_pages * page_size;
        snapshot.compressed_bytes = compressor_pages * page_size;
        snapshot.app_bytes = (internal_pages > purgeable_pages
                              ? internal_pages - purgeable_pages : 0) * page_size;
        snapshot.cached_bytes = (external_pages + purgeable_pages) * page_size;
        uint64_t total_memory = 0;
        size_t total_memory_size = sizeof(total_memory);
        if (sysctlbyname("hw.memsize", &total_memory, &total_memory_size, nullptr, 0) == 0) {
            const uint64_t reclaimable = (free_pages + speculative_pages + external_pages) * page_size;
            snapshot.memory_used_bytes = total_memory > reclaimable ? total_memory - reclaimable : 0;
        } else {
            snapshot.memory_used_bytes = (internal_pages + wired_pages + compressor_pages) * page_size;
        }
        snapshot.swap_in_pages = vm.swapins;
        snapshot.swap_out_pages = vm.swapouts;
        snapshot.page_size = page_size;
        snapshot.memory_available = true;
        snapshot.swap_activity_available = true;
    }

    mach_port_deallocate(mach_task_self(), host);

    struct xsw_usage swap{};
    size_t swap_size = sizeof(swap);
    if (sysctlbyname("vm.swapusage", &swap, &swap_size, nullptr, 0) == 0) {
        snapshot.swap_used_bytes = swap.xsu_used;
        snapshot.swap_total_bytes = swap.xsu_total;
        snapshot.swap_free_bytes = swap.xsu_avail;
        snapshot.swap_available = true;
    }

    int32_t pressure_level = 0;
    size_t pressure_size = sizeof(pressure_level);
    if (sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure_level,
                     &pressure_size, nullptr, 0) == 0) {
        snapshot.memory_pressure_level = pressure_level;
        snapshot.memory_pressure_available = true;
    }

    read_network_counters(snapshot);
    read_gpu(snapshot);
    sample_io_report(snapshot);
    return snapshot;
}

int32_t lm_read_processes(LMProcessSample *buffer, uint32_t capacity,
                          uint32_t *out_count, uint32_t *out_total) {
    if (buffer == nullptr || out_count == nullptr || out_total == nullptr) {
        return LM_PROCESS_UNAVAILABLE;
    }
    *out_count = 0;
    *out_total = 0;
    const int estimated = proc_listallpids(nullptr, 0);
    if (estimated <= 0) {
        return LM_PROCESS_UNAVAILABLE;
    }
    std::vector<pid_t> pids(static_cast<size_t>(estimated));
    const int actual = proc_listallpids(pids.data(),
                                        static_cast<int>(pids.size() * sizeof(pid_t)));
    if (actual <= 0) {
        return LM_PROCESS_UNAVAILABLE;
    }
    uint32_t valid_total = 0;
    for (int index = 0; index < actual; ++index) {
        const pid_t pid = pids[static_cast<size_t>(index)];
        if (pid <= 0) {
            continue;
        }
        struct proc_bsdinfo bsd{};
        if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, sizeof(bsd)) <= 0) {
            continue;
        }
        struct rusage_info_v6 usage{};
        const bool rusage_ok =
            proc_pid_rusage(pid, RUSAGE_INFO_V6,
                            reinterpret_cast<rusage_info_t *>(&usage)) == 0;
        char path[PROC_PIDPATHINFO_MAXSIZE] = {};
        proc_pidpath(pid, path, sizeof(path));

        LMProcessSample sample{};
        sample.abi_version = LM_PROCESS_ABI_VERSION;
        sample.struct_size = sizeof(LMProcessSample);
        sample.pid = bsd.pbi_pid;
        sample.ppid = bsd.pbi_ppid;
        sample.start_time_us = bsd.pbi_start_tvsec * 1000000ULL + bsd.pbi_start_tvusec;
        const char *name = bsd.pbi_name[0] != '\0' ? bsd.pbi_name : bsd.pbi_comm;
        strlcpy(sample.name, name, sizeof(sample.name));
        strlcpy(sample.path, path, sizeof(sample.path));
        if (rusage_ok) {
            sample.cpu_available = read_process_cpu_time(usage, sample.cpu_time_ns);
            sample.footprint_bytes = usage.ri_phys_footprint;
            sample.resident_bytes = usage.ri_resident_size;
            sample.disk_read_bytes = usage.ri_diskio_bytesread;
            sample.disk_write_bytes = usage.ri_diskio_byteswritten;
            sample.memory_available = 1;
            sample.disk_io_available = 1;
        }
        if (valid_total < capacity) {
            buffer[valid_total] = sample;
            *out_count = valid_total + 1;
        }
        ++valid_total;
    }
    *out_total = valid_total;
    return valid_total > capacity ? LM_PROCESS_BUFFER_TOO_SMALL : LM_PROCESS_OK;
}
