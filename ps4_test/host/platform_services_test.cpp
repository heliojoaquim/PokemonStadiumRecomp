#include <array>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fcntl.h>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <unistd.h>
#include <stdlib.h>

#include <time.h>

#include "ultramodern/platform/ps4_filesystem.hpp"
#include "ultramodern/platform/ps4_pcm.hpp"
#include "input_mapping.hpp"

namespace {
bool check(bool condition, const char* message) {
    if (!condition) {
        std::fprintf(stderr, "FAILED: %s\n", message);
    }
    return condition;
}
}

int main() {
    using ultramodern::platform::ps4::resolve_resource_path;

    bool passed = true;
    passed &= check(
        resolve_resource_path("assets/icon0.png") ==
            std::filesystem::path{"/app0/assets/icon0.png"},
        "resource path is rooted at /app0");
    try {
        (void)resolve_resource_path("../outside");
        passed &= check(false, "resource path rejects parent traversal");
    } catch (const std::invalid_argument&) {
    }
    try {
        (void)resolve_resource_path("/etc/passwd");
        passed &= check(false, "resource path rejects absolute paths");
    } catch (const std::invalid_argument&) {
    }

    const std::array<int16_t, 2> n64_frame{123, -456};
    std::array<int16_t, 2> ps4_frame{};
    ultramodern::platform::ps4::reorder_n64_stereo_frame(
        n64_frame.data(), ps4_frame.data());
    passed &= check(ps4_frame[0] == -456 && ps4_frame[1] == 123,
                    "N64 right-left samples are reordered to left-right");

    using ultramodern::platform::ps4::detail::PadInputState;
    using ultramodern::platform::ps4::detail::map_pad_input;
    PadInputState pad{};
    pad.left_x = 128;
    pad.left_y = 128;
    pad.right_x = 128;
    pad.right_y = 128;
    pad.cross = true;
    pad.circle = true;
    pad.options = true;
    pad.up = true;
    pad.l1 = true;
    auto mapped = map_pad_input(pad);
    passed &= check((mapped.buttons & 0x8000) != 0 &&
                        (mapped.buttons & 0x4000) != 0 &&
                        (mapped.buttons & 0x1000) != 0 &&
                        (mapped.buttons & 0x0800) != 0 &&
                        (mapped.buttons & 0x0020) != 0,
                    "PS4 face, start, d-pad, and shoulder mappings");
    passed &= check(mapped.stick_x == 0.0f && mapped.stick_y == 0.0f,
                    "centered stick stays inside the deadzone");

    pad = {};
    pad.left_x = 255;
    pad.left_y = 128;
    pad.right_x = 160;
    pad.right_y = 96;
    pad.r2_pressure = 128;
    mapped = map_pad_input(pad);
    passed &= check(mapped.stick_x > 0.9f && mapped.stick_y == 0.0f,
                    "left stick is normalized with the existing deadzone");
    passed &= check((mapped.buttons & 0x2000) != 0 &&
                        (mapped.buttons & 0x0001) != 0 &&
                        (mapped.buttons & 0x0008) != 0,
                    "half-press trigger and right-stick C-button mapping");
    pad.r2_pressure = 127;
    passed &= check((map_pad_input(pad).buttons & 0x2000) == 0,
                    "trigger below the half-press threshold stays released");

    std::array<char, 64> directory_template{};
    const std::string pattern =
        (std::filesystem::temp_directory_path() / "ps4-services-XXXXXX").string();
    std::memcpy(directory_template.data(), pattern.c_str(), pattern.size() + 1);
    char* directory_name = mkdtemp(directory_template.data());
    passed &= check(directory_name != nullptr, "create a unique filesystem test directory");
    if (directory_name == nullptr) {
        return 1;
    }

    const std::filesystem::path file_path =
        std::filesystem::path{directory_name} / "probe.bin";
    const int write_fd = open(file_path.c_str(), O_WRONLY | O_CREAT | O_EXCL, 0600);
    passed &= check(write_fd >= 0, "open a new writable file");
    if (write_fd >= 0) {
        constexpr char payload[] = "filesystem probe";
        const ssize_t written = write(write_fd, payload, sizeof(payload));
        passed &= check(written == static_cast<ssize_t>(sizeof(payload)),
                        "write file contents");
        passed &= check(close(write_fd) == 0, "close the written file");
    }

    const int read_fd = open(file_path.c_str(), O_RDONLY);
    passed &= check(read_fd >= 0, "open an existing file for reading");
    if (read_fd >= 0) {
        std::array<char, 32> content{};
        const ssize_t bytes_read = read(read_fd, content.data(), content.size());
        passed &= check(bytes_read == 17 && std::strcmp(content.data(), "filesystem probe") == 0,
                        "read back file contents");
        passed &= check(close(read_fd) == 0, "close the read file");
    }

    errno = 0;
    const int invalid_fd = open((file_path.parent_path() / "missing").c_str(), O_RDONLY);
    passed &= check(invalid_fd == -1 && errno == ENOENT,
                    "report a missing path as an error");

    timespec before{};
    timespec requested{0, 5'000'000};
    timespec after{};
    passed &= check(clock_gettime(CLOCK_MONOTONIC, &before) == 0,
                    "read the monotonic clock");
    passed &= check(nanosleep(&requested, nullptr) == 0, "sleep for a monotonic interval");
    passed &= check(clock_gettime(CLOCK_MONOTONIC, &after) == 0,
                    "read the monotonic clock after sleeping");
    const int64_t elapsed_ns =
        (static_cast<int64_t>(after.tv_sec) - static_cast<int64_t>(before.tv_sec)) *
            1'000'000'000LL +
        static_cast<int64_t>(after.tv_nsec) - static_cast<int64_t>(before.tv_nsec);
    passed &= check(elapsed_ns >= 4'000'000LL, "monotonic interval includes requested sleep");
    passed &= check(elapsed_ns < 1'000'000'000LL, "monotonic interval remains bounded");
    const int64_t elapsed_us = elapsed_ns / 1'000;
    const int64_t elapsed_ms = elapsed_ns / 1'000'000;
    passed &= check(elapsed_us >= 4'000 && elapsed_ms >= 4,
                    "microsecond and millisecond conversions preserve the interval");

    std::mutex mutex;
    std::condition_variable changed;
    bool finished = false;
    int shared_value = 0;
    std::thread worker([&] {
        {
            std::lock_guard lock{mutex};
            shared_value = 42;
            finished = true;
        }
        changed.notify_one();
    });
    {
        std::unique_lock lock{mutex};
        changed.wait(lock, [&] { return finished; });
    }
    worker.join();
    passed &= check(shared_value == 42, "thread synchronization shares data");

    std::error_code cleanup_error;
    std::filesystem::remove(file_path, cleanup_error);
    if (!cleanup_error) {
        std::filesystem::remove(directory_name, cleanup_error);
    }
    passed &= check(!cleanup_error, "remove the temporary filesystem test data");

    return passed ? 0 : 1;
}
