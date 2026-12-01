// QA host-side semantic test (libstdc++ on Linux). Not the Orbis libc++ build:
// it validates the C++ mechanism the fix relies on (error_code overloads do not
// throw; throwing overloads throw a std::exception-derived filesystem_error that
// the try/catch in recomp.cpp / the error_code branch in pi.cpp handle).
#include <cstdio>
#include <exception>
#include <filesystem>
#include <fstream>
#include <system_error>

namespace fs = std::filesystem;

int main() {
    int fails = 0;
    auto check = [&](bool ok, const char* what) {
        std::printf("[%s] %s\n", ok ? "PASS" : "FAIL", what);
        if (!ok) ++fails;
    };

    // Build a path whose parent is a regular FILE -> create_directories must fail (ENOTDIR).
    const fs::path base = fs::temp_directory_path() / "psr_qa_fs_semantics";
    fs::remove_all(base);
    fs::create_directories(base);
    { std::ofstream f(base / "afile"); f << "x"; }
    const fs::path bad_parent = base / "afile" / "saves";   // parent_path() of a "saves/x.bin"-like target

    // 1) error_code overload: must NOT throw, must report.
    {
        std::error_code ec;
        bool threw = false;
        try { fs::create_directories(bad_parent, ec); } catch (...) { threw = true; }
        check(!threw && bool(ec), "create_directories(error_code) reports without throwing");
        std::printf("       ec message: %s\n", ec.message().c_str());
    }

    // 2) throwing overload: throws filesystem_error, and it IS a std::exception
    //    (so the catch(const std::exception&) in recomp.cpp catches it).
    {
        bool caught_as_std_exception = false;
        std::string what;
        try { fs::create_directories(bad_parent); }
        catch (const std::exception& e) { caught_as_std_exception = true; what = e.what(); }
        catch (...) {}
        check(caught_as_std_exception, "throwing create_directories -> filesystem_error caught as std::exception");
        std::printf("       what(): %s\n", what.c_str());
    }

    // 3) remove(error_code) on a missing relative path: no throw, ec set (ENOENT not an error for remove? reports 0 or ENOENT)
    {
        std::error_code ec;
        bool threw = false;
        try { fs::remove(fs::path("definitely_missing_rom.z64"), ec); } catch (...) { threw = true; }
        check(!threw, "remove(error_code) on missing relative file does not throw");
    }

    // 4) Relative create_directories with an empty config_path ("" / "saves") succeeds in CWD
    //    on a writable CWD: demonstrates the EMPTY-config_path failure mode is only the
    //    side effect of CWD, i.e. the path is relative to where the process runs.
    {
        const fs::path old = fs::current_path();
        fs::current_path(base);
        std::error_code ec;
        fs::create_directories(fs::path("saves"), ec);
        check(!ec && fs::is_directory(base / "saves"), "relative 'saves' is created under CWD (side effect confined to CWD)");
        fs::current_path(old);
    }

    fs::remove_all(base);
    std::printf("== %d failure(s)\n", fails);
    return fails == 0 ? 0 : 1;
}
