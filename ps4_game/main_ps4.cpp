/*
 * Pokemon Stadium Recomp - PS4 (Orbis) entry point.
 *
 * Mirrors src/main/main.cpp (the desktop runner) with the desktop-only pieces
 * removed:
 *   - SDL window / audio device / controller  -> ultramodern PS4 adapters
 *   - TCP debug server, post-mortem, Ares worker, recomp-ui launcher, transfer
 *     pak launcher integration, audio probing  -> not built for Orbis
 *
 * Everything else is the same wiring the desktop runner uses: register the game
 * entry (with the 6MB expansion-RAM fix), register overlays and the RSP pre-task
 * hooks, register the libnaudio voice layouts, load and validate the ROM from
 * /app0/baserom.z64, call recomp::start with the callback set, and never return
 * from main (resident loop) with the GPU submit-done hygiene that keeps the
 * console from faulting on close (CE-34878-0).
 */

#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <chrono>
#include <filesystem>
#include <string>
#include <thread>
#include <unistd.h>

#include <orbis/libkernel.h>
#include <orbis/GnmDriver.h>
#include <orbis/UserService.h>

#include "ultramodern/ultramodern.hpp"
#include "ultramodern/renderer_context.hpp"
#include "ultramodern/error_handling.hpp"
#include "ultramodern/events.hpp"
#include "ultramodern/threads.hpp"
#include "ultramodern/platform/ps4.hpp"

#include "librecomp/game.hpp"
#include "librecomp/rsp.hpp"
#include "librecomp/audio_uaf_protect.hpp"
#include "librecomp/platform/ps4.hpp"

#include "app_paths.h"
#include "pokestadium_render.h"
#include "transfer_pak.h"

extern "C" void recomp_entrypoint(uint8_t* rdram, recomp_context* ctx);

// Provided by the generated lookup table (generated/lookup.cpp).
gpr get_entrypoint_address();

namespace pokestadium { void register_overlays(); }
namespace pokestadium::rsp { void register_pre_task_hooks(); }

extern RspUcodeFunc aspMain;
extern RspUcodeFunc gbTowerMain;
extern RspUcodeFunc gbTowerColorMain;
extern RspUcodeFunc njpgdspMain;

// ---------------------------------------------------------------- logging
// Dual: klog/stdout (ao vivo, quando a rede coopera) + /data/gate_log.txt
// (o canal autoritativo: puxavel via FTP apos o run, imune a queda).
#include <fcntl.h>
#include <signal.h>
#include <execinfo.h>   // orbis-compat: backtrace(3) over libc++'s unwinder

static int g_log_fd = -1;

static void file_log_init() {
    g_log_fd = open("/data/gate_log.txt", O_WRONLY | O_CREAT | O_TRUNC, 0644);
}

// stdout/stderr have no destination on the console (there is no TTY), so every
// diagnostic the runtime writes - asserts, std::terminate, the interpreter's
// opcode dumps, RT64/Mesa messages - was going nowhere and a crash arrived as a
// bare "signal=6". Point both at files and make them UNBUFFERED: a message
// written immediately before an abort must not sit in a buffer that never gets
// flushed.
static void redirect_stream(FILE* stream, const char* path) {
    if (freopen(path, "w", stream) == nullptr) {
        return;
    }
    setvbuf(stream, nullptr, _IONBF, 0);
}

static void file_log_str(const char* s) {
    if (g_log_fd >= 0) {
        (void)write(g_log_fd, s, strlen(s));
    }
}

static void ps4_log(const char* fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf) - 2, fmt, ap);
    va_end(ap);
    strcat(buf, "\n");
    sceKernelDebugOutText(0, buf);
    fputs(buf, stdout);
    fflush(stdout);
    file_log_str(buf);
}

// ---------------------------------------------------------------- crash map
// sigaction POSIX (o sceKernelInstallExceptionHandler nao existe nos headers do
// bundle). O handler grava o sinal + endereco do fault no ARQUIVO (persiste
// mesmo que o processo morra em seguida) e re-levanta o sinal default.
static void crash_handler(int sig, siginfo_t* info, void*) {
    char buf[256];
    const char* name = sig == SIGSEGV ? "SEGV" : sig == SIGBUS ? "BUS" : sig == SIGILL ? "ILL"
                     : sig == SIGFPE ? "FPE" : sig == SIGSYS ? "SYS" : sig == SIGABRT ? "ABRT" : "?";
    int n = snprintf(buf, sizeof(buf),
                     "\n=== CRASH: signal=%d (%s) fault_addr=%p code=%d ===\n",
                     sig, name, info ? info->si_addr : nullptr, info ? info->si_code : 0);
    sceKernelDebugOutText(0, buf);
    if (g_log_fd >= 0) {
        (void)write(g_log_fd, buf, n);
    }
    if (info != nullptr) {
        // siginfo layout on this kernel is FreeBSD's, not musl's, so si_code is
        // only meaningful when it looks like one of the SI_* values.
        int n2 = snprintf(buf, sizeof(buf), "=== CRASH: si_code raw=%d si_addr=%p ===\n",
                          info->si_code, info->si_addr);
        if (g_log_fd >= 0) (void)write(g_log_fd, buf, n2);
        fprintf(stderr, "%s", buf);
    }
    // HOST BACKTRACE. Every abort() in this tree prints a reason to stderr, and
    // stderr was captured and empty - so the abort comes from code that does not
    // (libc++ hardening, Mesa/RADV internals, a null-symbol path). The frames are
    // the only thing that identifies it. Addresses are module-relative to the
    // anchor below: subtract (anchor_runtime - anchor_link) and look the result
    // up in ps4_game.oelf (nm/addr2line). See tools/resolve_crash.sh.
    {
        void* frames[32];
        const int nf = backtrace(frames, (int)(sizeof(frames) / sizeof(frames[0])));
        int w = snprintf(buf, sizeof(buf), "=== CRASH: anchor=%p frames=%d ===\n",
                         (void*)&crash_handler, nf);
        if (g_log_fd >= 0) (void)write(g_log_fd, buf, w);
        fprintf(stderr, "%s", buf);
        for (int i = 0; i < nf; i++) {
            w = snprintf(buf, sizeof(buf), "=== CRASH: frame[%02d]=0x%016llx ===\n",
                         i, (unsigned long long)(uintptr_t)frames[i]);
            if (g_log_fd >= 0) (void)write(g_log_fd, buf, w);
            fprintf(stderr, "%s", buf);
        }
        fflush(stderr);
    }
    if (g_log_fd >= 0) {
        fsync(g_log_fd);
    }
    signal(sig, SIG_DFL);
    raise(sig);
}

static void install_crash_handlers() {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = crash_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    const int signals[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGSYS, SIGABRT};
    for (int s : signals) {
        sigaction(s, &sa, nullptr);
    }
}

// ---------------------------------------------------------------- paths
// The packaged build lives in /app0 (read-only); everything the game writes at
// runtime goes to the save-data mount registered below, so the "exe dir" for
// runtime files is /app0 (extras.c only opens logs there, best effort).
namespace pkmnstadium {
std::filesystem::path exe_dir() {
    return std::filesystem::path("/app0");
}

std::filesystem::path app_file(const std::string& name) {
    return exe_dir() / name;
}
} // namespace pkmnstadium

extern "C" const char* psr_app_file_c(const char* name, char* out, unsigned long out_size) {
    if (out == nullptr || out_size == 0) {
        return "";
    }
    const std::string path = pkmnstadium::app_file(name != nullptr ? name : "").string();
    std::snprintf(out, out_size, "%s", path.c_str());
    return out;
}

// ---------------------------------------------------------------- RSP ucode
// Same selection the desktop runner makes, minus the diagnostic capture
// wrappers (main.cpp's aspMain_capture/audcmd_record are desktop-only probes).
static bool rdram_be_word_matches(uint8_t* rdram, uint32_t vaddr, uint32_t expected) {
    constexpr uint32_t kRdramSize = 0x800000u;
    if (rdram == nullptr) {
        return false;
    }
    const uint32_t paddr = vaddr & 0x1FFFFFFFu;
    if (paddr > kRdramSize - sizeof(uint32_t)) {
        return false;
    }
    const uint32_t actual = (uint32_t(rdram[(paddr + 0) ^ 3]) << 24) |
                            (uint32_t(rdram[(paddr + 1) ^ 3]) << 16) |
                            (uint32_t(rdram[(paddr + 2) ^ 3]) << 8) |
                            (uint32_t(rdram[(paddr + 3) ^ 3]) << 0);
    return actual == expected;
}

static RspUcodeFunc* get_rsp_microcode(uint8_t* rdram, const OSTask* task) {
    // Same boot-signature detection the desktop runner uses (task_boot_matches):
    // the microcode boot block lives at t.ucode_boot and its size selects the
    // GB Tower variant.
    const uint32_t boot = uint32_t(task->t.ucode_boot);
    if ((boot != 0) && (uint32_t(task->t.ucode_boot_size) == 0xA40u) &&
        rdram_be_word_matches(rdram, boot + 0, 0x401A6000u) &&
        rdram_be_word_matches(rdram, boot + 4, 0xC800207Cu)) {
        return gbTowerMain;
    }
    if ((boot != 0) && (uint32_t(task->t.ucode_boot_size) == 0x9E4u) &&
        rdram_be_word_matches(rdram, boot + 0, 0x401A6000u) &&
        rdram_be_word_matches(rdram, boot + 4, 0xC800207Cu)) {
        return gbTowerColorMain;
    }

    switch (task->t.type) {
        case M_AUDTASK:   return aspMain;
        case M_NJPEGTASK: return njpgdspMain;
        default:
            ps4_log("[PSR] unknown RSP task type %u", uint32_t(task->t.type));
            return nullptr;
    }
}

// ---------------------------------------------------------------- callbacks
static ultramodern::gfx_callbacks_t::gfx_data_t create_gfx() {
    // No client graphics API to initialise: the RT64 render context owns the
    // Vulkan device and the headless Orbis swap chain.
    return {};
}

static ultramodern::renderer::WindowHandle create_window(ultramodern::gfx_callbacks_t::gfx_data_t) {
    // The Orbis RenderWindow is an opaque void*; RT64 creates its own
    // VK_EXT_headless_surface, so there is no native window to hand over.
    return {};
}

static void update_gfx(void*) {
    // No window events to pump on the console.
}

static void error_message_box(const char* msg) {
    ps4_log("[PSR] error: %s", msg != nullptr ? msg : "(null)");
}

static std::string get_game_thread_name(const OSThread*) {
    return "Game";
}

static void vi_callback() {
    // Frames are counted by the render context; nothing to do per VI here.
}

// ------------------------------------------- graceful close (CE-34878-0 fix)
// O kernel espera o handshake sceGnmSubmitDone no suspend/close. O RADV
// sinaliza dentro do present do WSI — e o JOGO apresenta 60x/s continuamente,
// entao o handshake fica fresco no suspend sem watchdog nenhum. (O watchdog
// com sceSystemServiceGetStatus foi removido: o import libSceSystemService
// e suspeito de morte no loader em FW 13.50 — o jogo nunca chegou ao main
// com ele linkado — e oStremio-PS4 so precisa dele porque PAUSA o render.)

int main() {
    file_log_init();
    // Capture both stdio streams (asserts, std::terminate, the interpreter
    // floor's diagnostics, RT64/Mesa messages) into fetchable files. Without a
    // TTY redirect on the console they go nowhere and a SIGABRT arrives with no
    // message at all - which is exactly what happened in the 04:46 run.
    redirect_stream(stdout, "/data/psr_stdout.log");
    redirect_stream(stderr, "/data/psr_stderr.log");
    fprintf(stderr, "=== psr stderr capture alive (unbuffered) ===\n");
    fprintf(stdout, "=== psr stdout capture alive (unbuffered) ===\n");
    install_crash_handlers();
    {
        char boot_line[128];
        snprintf(boot_line, sizeof(boot_line), "=== game run start %ld ===\n", (long)time(nullptr));
        file_log_str(boot_line);
        sceKernelDebugOutText(0, boot_line);
    }
    ps4_log("================================================================");
    ps4_log("  Pokemon Stadium Recomp - PS4 (Orbis)");
    ps4_log("================================================================");

    // ---- storage (save data mount) ------------------------------------
    int32_t user_id = 0;
    int32_t user_rc = sceUserServiceInitialize(nullptr);
    if ((user_rc == 0) || (user_rc == ORBIS_USER_SERVICE_ERROR_ALREADY_INITIALIZED)) {
        if (sceUserServiceGetInitialUser(&user_id) != 0) {
            user_id = 0;
        }
    }
    else {
        ps4_log("[PSR] sceUserServiceInitialize failed: 0x%08X", uint32_t(user_rc));
    }
    ps4_log("[PSR] user id: %d", user_id);

    try {
        recomp::initialize_ps4_storage(user_id, "PokemonStadiumRecomp", 1024);
        ps4_log("[PSR] save data mounted");
    }
    catch (const std::exception& e) {
        ps4_log("[PSR] save data mount failed: %s (saves disabled)", e.what());
    }

    // ---- config / game registration -----------------------------------
    // config_path is the MOUNTED SAVE DATA: recomp::initialize_ps4_storage()
    // above registers it (librecomp/src/platform/ps4.cpp). It must not be
    // overwritten here - registering /app0 made every save and the mods scan
    // land on the read-only package mount, so saves silently failed.
    // /app0 is only the read-only asset root (the ROM, see below); console
    // logs go to it best-effort from extras.c.
    recomp::Version project_version{0, 1, 0, "ps4"};

    pkmnstadium::transfer_pak::initialize();

    recomp::GameEntry game{};
    game.rom_hash = 0x6E46EACF8F27011DULL; // XXH3_64bits of baserom.z64 (US v1.0)
    game.internal_name = "POKEMON STADIUM";
    game.game_id = u8"pokestadium.us.1.0";
    game.mod_game_id = "pokestadium";
    game.save_type = recomp::SaveType::Flashram;
    game.is_enabled = true;
    game.has_compressed_code = false;
    game.entrypoint_address = get_entrypoint_address();
    game.entrypoint = recomp_entrypoint;

    // Force gExpansionRAMStart before Util_InitMainPools picks the 6MB pool
    // (same one-time runtime fact the desktop runner forces).
    game.on_init_callback = [](uint8_t* rdram, recomp_context*) {
        constexpr uint32_t paddr = 0x00068B90u;
        rdram[(paddr + 0) ^ 3] = 0;
        rdram[(paddr + 1) ^ 3] = 0;
        rdram[(paddr + 2) ^ 3] = 0;
        rdram[(paddr + 3) ^ 3] = 1;
        ps4_log("[PSR] on_init: forced gExpansionRAMStart=1 (POOL_END_6MB)");
    };

    recomp::register_game(game);
    ps4_log("[PSR] game registered");

    pokestadium::register_overlays();
    ps4_log("[PSR] overlays registered");

    pokestadium::rsp::register_pre_task_hooks();
    ps4_log("[PSR] rsp pre-task hooks registered");

    // libnaudio voice layouts (see the desktop runner for the derivation).
    {
        librecomp::audio_uaf::VoiceLayout layout{};
        layout.n_syn_var_vaddr = 0x80078584u;
        layout.alloc_list_offset = 0x0Cu;
        layout.lame_list_offset = 0x14u;
        layout.voice_em_motion_offset = 0x84u;
        layout.voice_dc_table_offset = 0x20u;
        layout.voice_em_motion_stopped_value = 0u;
        layout.max_voice_count = 64u;
        layout.voice_dc_state_offset = 0x0Cu;
        layout.voice_dc_sample_offset = 0x30u;
        layout.voice_dc_lastsam_offset = 0x34u;
        layout.voice_dc_first_offset = 0x38u;
        librecomp::audio_uaf::register_voice_layout(layout);
    }
    {
        librecomp::audio_uaf::SecondaryVoiceTableLayout sec{};
        sec.count_vaddr = 0x800FC7CCu;
        sec.array_ptr_vaddr = 0x800FC7D0u;
        sec.voice_size = 0x150u;
        sec.max_voice_count = 64u;
        sec.chain_step_count = 2u;
        sec.chain_offsets[0] = 0x90u;
        sec.chain_offsets[1] = 0x2Cu;
        sec.silence_field_offset = 0x38u;
        sec.silence_value = 0u;
        librecomp::audio_uaf::register_secondary_voice_table(sec);
    }
    ps4_log("[PSR] audio voice layouts registered");

    // ---- ROM ----------------------------------------------------------
    const std::filesystem::path rom_path = "/app0/baserom.z64";
    std::u8string game_id = game.game_id;
    if (!std::filesystem::exists(rom_path)) {
        ps4_log("[PSR] FATAL: ROM not found at %s", rom_path.string().c_str());
        for (;;) {
            sceGnmSubmitDone();
            sleep(1);
        }
    }
    const recomp::RomValidationError rom_err = recomp::select_rom(rom_path, game_id);
    if (rom_err != recomp::RomValidationError::Good) {
        ps4_log("[PSR] FATAL: ROM validation failed (%d) for %s", int(rom_err), rom_path.string().c_str());
        for (;;) {
            sceGnmSubmitDone();
            sleep(1);
        }
    }
    ps4_log("[PSR] ROM ok");

    // ---- boot ---------------------------------------------------------
    std::thread([game_id]() {
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
        recomp::start_game(game_id);
        ps4_log("[PSR] start_game fired");
    }).detach();

    recomp::rsp::callbacks_t rsp_callbacks{ .get_rsp_microcode = get_rsp_microcode };
    ultramodern::renderer::callbacks_t renderer_callbacks{ .create_render_context = pokestadium::renderer::create_render_context };
    ultramodern::audio_callbacks_t audio_callbacks = ultramodern::platform::ps4::audio_callbacks();
    ultramodern::input::callbacks_t input_callbacks = ultramodern::platform::ps4::input_callbacks();
    ultramodern::gfx_callbacks_t gfx_callbacks{
        .create_gfx = create_gfx,
        .create_window = create_window,
        .update_gfx = update_gfx,
    };
    ultramodern::events::callbacks_t events_callbacks{ .vi_callback = vi_callback };
    ultramodern::error_handling::callbacks_t error_handling_callbacks{ .message_box = error_message_box };
    ultramodern::threads::callbacks_t threads_callbacks{ .get_game_thread_name = get_game_thread_name };

    ps4_log("[PSR] starting recomp::start");
    recomp::start(
        project_version,
        {}, // window handle: created by create_window (none on Orbis)
        rsp_callbacks,
        renderer_callbacks,
        audio_callbacks,
        input_callbacks,
        gfx_callbacks,
        events_callbacks,
        error_handling_callbacks,
        threads_callbacks);

    // ---- resident loop ------------------------------------------------
    ps4_log("[PSR] recomp::start returned; entering resident loop");
    for (;;) {
        sceGnmSubmitDone();
        sleep(1);
    }
}
