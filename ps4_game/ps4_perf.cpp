// ps4_perf.cpp — Conker-style performance log for the Stadium PS4 port.
//
// Timers, not sampling (the same reasoning as Conker's ps4_perf.cpp): the
// stages that matter time themselves. src/main/rt64_render_context.cpp wraps
// the RT64 display-list work of send_dl() with ps4_perf_begin/end
// (PS4_PERF_DISPLAY_LIST); every 5 s a reporter thread writes one line:
//
//   perf: game 6.5 fps | dl 174.7 ms (cpu 160.2)
//
// "game" is the display lists the game sent (its own frame rate); "dl" is the
// wall time per display list (waits included) and the thread's CPU time
// within it. The line lands in two places:
//   * the klog (sceKernelDebugOutText) — _listen_klog.ps1 captures it live;
//   * /data/psr_perf.log — pullable via FTP after the run (O_APPEND per line,
//     open/write/close, so a crash never loses what was already reported).
//
// Platform notes (all proven on hardware in this project):
//   * stdio (fprintf/fputs/printf) does NOT deliver on this libc — the only
//     reliable write primitive is raw open(2)/write(2) with a partial-write
//     loop (see main_ps4.cpp raw_write_all). The reporter therefore never
//     touches stdio for the file.
//   * clock_gettime is --wrap'ed by the link (ps4_clock_wrap.cpp) onto the
//     RDTSC fast path; calling it normally picks that up for free.
//     CLOCK_THREAD_CPUTIME_ID is 14 on FreeBSD/Orbis.
//   * std::thread is safe: the pthread_create wrapper (ps4_thread_wrap.cpp)
//     applies affinity 0x7F and a 2 MiB stack floor to every thread.
//   * The hot path (begin/end) allocates nothing and never logs: two
//     clock_gettime calls and relaxed atomic adds only. A freeze can be a
//     lock the log or the heap needs, so timing paths must not touch either.
//
// The reporter starts LAZY on the first ps4_perf_begin (not on set_enabled):
// send_dl begins timing immediately, and no boot-order coupling with
// main_ps4.cpp is needed. Enabled by default — the point of the log is to
// collect data on every boot without an interactive switch.

#include <atomic>
#include <cstdint>
#include <cstdio>   // snprintf
#include <cstring>
#include <thread>
#include <chrono>

#include <fcntl.h>
#include <time.h>
#include <unistd.h>

#include <orbis/libkernel.h>   // sceKernelDebugOutText (klog, live capture)

namespace {

constexpr clockid_t THREAD_CPU_CLOCK = 14;  // FreeBSD CLOCK_THREAD_CPUTIME_ID

// Stage ids: values match Conker's ps4_platform.h enum so cross-referencing
// the two projects' logs stays trivial. Only PS4_PERF_DISPLAY_LIST is fed by
// the runtime today; the rest exist so future hooks (audio, present, VI)
// slot in without renumbering.
enum {
    PS4_PERF_DISPLAY_LIST = 0,
    PS4_PERF_AUDIO,
    PS4_PERF_WORKLOAD,
    PS4_PERF_PRESENT,
    PS4_PERF_SHADER,
    PS4_PERF_UI,
    PS4_PERF_VI,
    PS4_PERF_COUNT
};

struct Stage {
    std::atomic<uint64_t> count{ 0 };
    std::atomic<uint64_t> wall_ns{ 0 };
    std::atomic<uint64_t> cpu_ns{ 0 };
};

Stage stages[PS4_PERF_COUNT];
std::atomic<bool> enabled{ true };
std::atomic<bool> reporter_started{ false };

// The item each thread is timing (a thread times one stage at a time).
thread_local uint64_t begin_wall = 0;
thread_local uint64_t begin_cpu = 0;

uint64_t read_clock(clockid_t clock) {
    timespec ts{};
    if (clock_gettime(clock, &ts) != 0)
        return 0;
    return static_cast<uint64_t>(ts.tv_sec) * 1000000000ull + static_cast<uint64_t>(ts.tv_nsec);
}

// Raw write-all: the ONLY primitive that delivers on this platform
// (fprintf/fputs leave 0-byte files even unbuffered — see main_ps4.cpp).
// Loops over partial writes; gives up on the first hard error.
void raw_write_all(int fd, const char* s, size_t n) {
    while (fd >= 0 && n > 0) {
        const ssize_t w = write(fd, s, n);
        if (w <= 0)
            return;
        s += w;
        n -= static_cast<size_t>(w);
    }
}

void emit_line(const char* line, size_t n) {
    // 1) klog — the live listener path (_listen_klog.ps1 on the host).
    sceKernelDebugOutText(0, line);
    // 2) file — authoritative pull-via-FTP path, append per report.
    const int fd = open("/data/psr_perf.log", O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        raw_write_all(fd, line, n);
        close(fd);
    }
}

void reporter() {
    uint64_t last_count = 0, last_wall = 0, last_cpu = 0;
    uint64_t last_audio_count = 0, last_audio_wall = 0;
    for (;;) {
        std::this_thread::sleep_for(std::chrono::seconds(5));
        if (!enabled.load(std::memory_order_relaxed))
            continue;

        const uint64_t count = stages[PS4_PERF_DISPLAY_LIST].count.load();
        const uint64_t wall = stages[PS4_PERF_DISPLAY_LIST].wall_ns.load();
        const uint64_t cpu = stages[PS4_PERF_DISPLAY_LIST].cpu_ns.load();
        const uint64_t n = count - last_count;

        char line[512];
        int len;
        if (n > 0) {
            const double fps = static_cast<double>(n) / 5.0;
            const double ms = static_cast<double>(wall - last_wall) / 1e6 / static_cast<double>(n);
            const double cpu_ms = static_cast<double>(cpu - last_cpu) / 1e6 / static_cast<double>(n);
            len = snprintf(line, sizeof(line) - 2,
                           "perf: game %.1f fps | dl %.1f ms (cpu %.1f)",
                           fps, ms, cpu_ms);
        } else {
            len = snprintf(line, sizeof(line) - 2,
                           "perf: game 0.0 fps | dl -- ms (cpu --) [no new display lists in window]");
        }
        last_count = count;
        last_wall = wall;
        last_cpu = cpu;

        // Audio shows up in the same window when the SP task thread is fed.
        const uint64_t ac = stages[PS4_PERF_AUDIO].count.load();
        const uint64_t aw = stages[PS4_PERF_AUDIO].wall_ns.load();
        if (ac > last_audio_count) {
            snprintf(line + len, sizeof(line) - static_cast<size_t>(len) - 2,
                     " | audio %.1f/s %.1f ms",
                     static_cast<double>(ac - last_audio_count) / 5.0,
                     static_cast<double>(aw - last_audio_wall) / 1e6 / static_cast<double>(ac - last_audio_count));
            last_audio_wall = aw;
        }
        last_audio_count = ac;

        if (len > 0) {
            line[len] = '\n';
            line[len + 1] = '\0';
            emit_line(line, static_cast<size_t>(len) + 1);
        }
    }
}

// LAZY, idempotent reporter start: the first timed stage boots the reporter.
// exchange() guarantees exactly one thread wins and spawns the thread.
void ensure_reporter() {
    if (!reporter_started.exchange(true, std::memory_order_acq_rel)) {
        std::thread(reporter).detach();
    }
}

} // namespace

extern "C" void ps4_perf_begin(int stage) {
    (void)stage;
    if (!enabled.load(std::memory_order_relaxed))
        return;
    ensure_reporter();
    begin_wall = read_clock(CLOCK_MONOTONIC);
    begin_cpu = read_clock(THREAD_CPU_CLOCK);
}

extern "C" void ps4_perf_end(int stage) {
    if (stage < 0 || stage >= PS4_PERF_COUNT || begin_wall == 0)
        return;
    const uint64_t wall = read_clock(CLOCK_MONOTONIC);
    const uint64_t cpu = read_clock(THREAD_CPU_CLOCK);
    Stage& s = stages[stage];
    s.count.fetch_add(1, std::memory_order_relaxed);
    s.wall_ns.fetch_add(wall - begin_wall, std::memory_order_relaxed);
    if (cpu >= begin_cpu)
        s.cpu_ns.fetch_add(cpu - begin_cpu, std::memory_order_relaxed);
    begin_wall = 0;
}

extern "C" int ps4_perf_enabled(void) {
    return enabled.load() ? 1 : 0;
}

extern "C" void ps4_perf_set_enabled(int on) {
    enabled.store(on != 0);
    if (on)
        ensure_reporter();
}
