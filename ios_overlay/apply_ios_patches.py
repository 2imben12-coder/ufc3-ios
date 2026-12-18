#!/usr/bin/env python3
"""
apply_ios_patches.py — Comprehensive iOS ARM64 patcher for ReXGlue SDK (bd833a2a) & UFC3ReX.
Port by Miaomiaocutene.

Usage:
  python3 ios_overlay/apply_ios_patches.py --sdk work/rexglue-sdk --game work/UFC3ReX
"""

import argparse
import pathlib
import re
import sys


def patch_file(path: pathlib.Path, transform, label: str) -> bool:
    if not path.exists():
        print(f"[SKIP] {label}: {path} not found")
        return False
    orig = path.read_text(encoding="utf-8", errors="ignore")
    updated = transform(orig)
    if updated != orig:
        path.write_text(updated, encoding="utf-8")
        print(f"[PATCHED] {label}: {path}")
        return True
    print(f"[OK/UNCHANGED] {label}: {path}")
    return False


# ==============================================================================
# PART 1: ReXGlue SDK iOS Patches
# ==============================================================================
def patch_rexglue_sdk(sdk_dir: pathlib.Path) -> None:
    print(f"\n=== Patching ReXGlue SDK at {sdk_dir} ===")

    # 1. Replace MSVC-only _byteswap_* intrinsics with Clang builtins
    repls = [
        ("_byteswap_ulong(", "__builtin_bswap32("),
        ("_byteswap_ushort(", "__builtin_bswap16("),
        ("_byteswap_uint64(", "__builtin_bswap64("),
    ]
    for base in ("src", "include"):
        p = sdk_dir / base
        if not p.exists():
            continue
        for f in p.rglob("*"):
            if f.suffix in (".cpp", ".cc", ".c", ".h", ".hpp", ".mm"):
                txt = f.read_text(encoding="utf-8", errors="ignore")
                new_txt = txt
                for old, new in repls:
                    new_txt = new_txt.replace(old, new)
                if new_txt != txt:
                    f.write_text(new_txt, encoding="utf-8")
                    print(f"[PATCHED] MSVC byteswap: {f.relative_to(sdk_dir)}")

    # 2. Fix missing cvar definition FLAGS_draw_resolution_scaled_texture_offsets_storage_() in librexgpu-xenos
    #    (upstream only defines it in dxbc_translator_fetch.cpp, which is skipped when D3D12 is OFF)
    flags_cpp = sdk_dir / "src/graphics/flags.cpp"
    if flags_cpp.exists():
        ftxt = flags_cpp.read_text(encoding="utf-8", errors="ignore")
        if "draw_resolution_scaled_texture_offsets" not in ftxt:
            ftxt += '\n#if !defined(REX_HAS_D3D12)\nREXCVAR_DEFINE_BOOL(draw_resolution_scaled_texture_offsets, true, "GPU/Shader", "Apply resolution scaled texture offsets");\n#endif\n'
            flags_cpp.write_text(ftxt, encoding="utf-8")
            print("[PATCHED] Added missing cvar draw_resolution_scaled_texture_offsets in src/graphics/flags.cpp")

    # 3. CMakeLists.txt: define REX_PLATFORM_IOS=1 and skip codegen/rexglue CLI on iOS
    def patch_root_cm(txt: str) -> str:
        if "REX_PLATFORM_IOS=1" not in txt:
            txt = txt.replace(
                "add_compile_definitions(REX_PLATFORM_MAC=1)",
                "add_compile_definitions(REX_PLATFORM_MAC=1)\n    if(IOS)\n        add_compile_definitions(REX_PLATFORM_IOS=1)\n    endif()"
            )
        if "if(NOT IOS)\n    add_subdirectory(src/codegen)" not in txt:
            txt = re.sub(
                r'add_subdirectory\(src/codegen\)\s*\nadd_subdirectory\(src/rexglue\)',
                'if(NOT IOS)\n    add_subdirectory(src/codegen)\n    add_subdirectory(src/rexglue)\nendif()',
                txt
            )
        return txt
    patch_file(sdk_dir / "CMakeLists.txt", patch_root_cm, "CMakeLists.txt (REX_PLATFORM_IOS & skip codegen)")

    # 4. thirdparty/CMakeLists.txt: skip vulkan-loader & moltenvk on iOS; tune SDL3 flags for iOS
    def patch_tp_cm(txt: str) -> str:
        txt = txt.replace(
            "    if(APPLE)\n        list(APPEND REQUIRED_SUBMODULES vulkan-loader moltenvk)",
            "    if(APPLE AND NOT IOS)\n        list(APPEND REQUIRED_SUBMODULES vulkan-loader moltenvk)"
        )
        txt = txt.replace(
            "    if(APPLE)\n        # Build the loader and MoltenVK revisions",
            "    if(APPLE AND NOT IOS)\n        # Build the loader and MoltenVK revisions"
        )
        if "if(IOS)\n    set(SDL_UNIX_CONSOLE_BUILD OFF" not in txt:
            txt = txt.replace(
                "add_subdirectory(sdl3)",
                "if(IOS)\n    set(SDL_UNIX_CONSOLE_BUILD OFF CACHE BOOL \"\" FORCE)\n    set(SDL_DIALOG OFF CACHE BOOL \"\" FORCE)\nendif()\nadd_subdirectory(sdl3)"
            )
        return txt
    patch_file(sdk_dir / "thirdparty/CMakeLists.txt", patch_tp_cm, "thirdparty/CMakeLists.txt (skip vulkan-loader/moltenvk & SDL3 iOS)")

    # 5. cmake/rexglue_export_targets.cmake: guard rexcodegen target
    def patch_export_cm(txt: str) -> str:
        if "if(TARGET rexcodegen)" not in txt:
            txt = txt.replace(
                "set_target_properties(rexcodegen PROPERTIES EXPORT_NAME codegen)",
                "if(TARGET rexcodegen)\n    set_target_properties(rexcodegen PROPERTIES EXPORT_NAME codegen)\nendif()"
            )
        return txt
    patch_file(sdk_dir / "cmake/rexglue_export_targets.cmake", patch_export_cm, "cmake/rexglue_export_targets.cmake")

    # 6. cmake/rexglue_install.cmake: guard rexglue CLI & macOS Vulkan runtime files on iOS
    def patch_install_cm(txt: str) -> str:
        if "if(TARGET rexglue)" not in txt:
            txt = re.sub(
                r'(install\s*\(\s*TARGETS\s+rexglue\b[^)]*\))',
                r'if(TARGET rexglue)\n\1\nendif()',
                txt,
                flags=re.DOTALL
            )
        txt = txt.replace(
            "if(APPLE AND REXGLUE_USE_VULKAN)",
            "if(APPLE AND NOT IOS AND REXGLUE_USE_VULKAN)"
        )
        return txt
    patch_file(sdk_dir / "cmake/rexglue_install.cmake", patch_install_cm, "cmake/rexglue_install.cmake")

    # 7. cmake/rexglue_helpers.cmake: skip _rexglue_stage_macos_vulkan_runtime on iOS
    def patch_helpers_cm(txt: str) -> str:
        return txt.replace(
            "if(APPLE AND REXGLUE_USE_VULKAN)",
            "if(APPLE AND NOT IOS AND REXGLUE_USE_VULKAN)"
        )
    patch_file(sdk_dir / "cmake/rexglue_helpers.cmake", patch_helpers_cm, "cmake/rexglue_helpers.cmake")

    # 8. cmake/rexglueConfig.cmake.in: skip imported macOS vulkan-loader / moltenvk on iOS
    def patch_config_in(txt: str) -> str:
        return txt.replace(
            "    if(APPLE)\n        if(NOT TARGET rex::vulkan-loader)",
            "    if(APPLE AND NOT IOS)\n        if(NOT TARGET rex::vulkan-loader)"
        )
    patch_file(sdk_dir / "cmake/rexglueConfig.cmake.in", patch_config_in, "cmake/rexglueConfig.cmake.in")

    # 9. src/core/memory_posix.cpp:
    #    - Avoid <mach/mach_vm.h> on iOS (use <mach/vm_map.h> + vm_region_64)
    #    - Do not use MAP_JIT on iOS
    #    - Back shared guest memory via unlinked sparse file in TMPDIR instead of shm_open on iOS
    def patch_memory_posix(txt: str) -> str:
        if "REX_PLATFORM_IOS" in txt:
            return txt
        txt = txt.replace(
            "#if REX_PLATFORM_MAC\n#include <mach/mach.h>\n#include <mach/mach_vm.h>\n#include <mach/vm_region.h>\n#endif  // REX_PLATFORM_MAC",
            "#if REX_PLATFORM_MAC\n#include <mach/mach.h>\n#if !REX_PLATFORM_IOS\n#include <mach/mach_vm.h>\n#else\n#include <mach/vm_map.h>\n#include <cstdlib>\n#endif\n#include <mach/vm_region.h>\n#endif  // REX_PLATFORM_MAC"
        )
        txt = txt.replace(
            "#if REX_PLATFORM_MAC\n  if (access == PageAccess::kExecuteReadWrite || access == PageAccess::kExecuteReadOnly) {\n    flags |= MAP_JIT;\n  }",
            "#if REX_PLATFORM_MAC\n#if !REX_PLATFORM_IOS\n  if (access == PageAccess::kExecuteReadWrite || access == PageAccess::kExecuteReadOnly) {\n    flags |= MAP_JIT;\n  }\n#endif"
        )
        old_query = """#if REX_PLATFORM_MAC
  mach_vm_address_t address = reinterpret_cast<mach_vm_address_t>(base_address);
  mach_vm_size_t region_size = 0;
  vm_region_basic_info_data_64_t info;
  mach_msg_type_number_t info_count = VM_REGION_BASIC_INFO_COUNT_64;
  mach_port_t object_name;

  kern_return_t kr =
      mach_vm_region(mach_task_self(), &address, &region_size, VM_REGION_BASIC_INFO_64,
                     reinterpret_cast<vm_region_info_t>(&info), &info_count, &object_name);
  if (kr != KERN_SUCCESS) {
    return false;
  }
  if (address > reinterpret_cast<mach_vm_address_t>(base_address)) {
    return false;
  }

  length = static_cast<size_t>((address + region_size) -
                               reinterpret_cast<mach_vm_address_t>(base_address));"""
        new_query = """#if REX_PLATFORM_MAC
#if REX_PLATFORM_IOS
  vm_address_t address = reinterpret_cast<vm_address_t>(base_address);
  vm_size_t region_size = 0;
  vm_region_basic_info_data_64_t info;
  mach_msg_type_number_t info_count = VM_REGION_BASIC_INFO_COUNT_64;
  mach_port_t object_name;

  kern_return_t kr =
      vm_region_64(mach_task_self(), &address, &region_size, VM_REGION_BASIC_INFO_64,
                   reinterpret_cast<vm_region_info_t>(&info), &info_count, &object_name);
  if (kr != KERN_SUCCESS) {
    return false;
  }
  if (address > reinterpret_cast<vm_address_t>(base_address)) {
    return false;
  }

  length = static_cast<size_t>((address + region_size) -
                               reinterpret_cast<vm_address_t>(base_address));
#else
  mach_vm_address_t address = reinterpret_cast<mach_vm_address_t>(base_address);
  mach_vm_size_t region_size = 0;
  vm_region_basic_info_data_64_t info;
  mach_msg_type_number_t info_count = VM_REGION_BASIC_INFO_COUNT_64;
  mach_port_t object_name;

  kern_return_t kr =
      mach_vm_region(mach_task_self(), &address, &region_size, VM_REGION_BASIC_INFO_64,
                     reinterpret_cast<vm_region_info_t>(&info), &info_count, &object_name);
  if (kr != KERN_SUCCESS) {
    return false;
  }
  if (address > reinterpret_cast<mach_vm_address_t>(base_address)) {
    return false;
  }

  length = static_cast<size_t>((address + region_size) -
                               reinterpret_cast<mach_vm_address_t>(base_address));
#endif"""
        txt = txt.replace(old_query, new_query)

        old_shm = """  oflag |= O_CREAT;
  auto full_path = MakeShmName(path);
  int ret = shm_open(full_path.c_str(), oflag, 0777);
  if (ret < 0) {
    return kFileMappingHandleInvalid;
  }
  if (rex_ftruncate64(ret, static_cast<off_t>(length)) != 0) {
    close(ret);
    shm_unlink(full_path.c_str());
    return kFileMappingHandleInvalid;
  }
  return static_cast<FileMappingHandle>(ret);"""
        new_shm = """#if REX_PLATFORM_IOS
  const char* tmpdir = std::getenv("TMPDIR");
  std::string tmpl = (tmpdir && tmpdir[0]) ? std::string(tmpdir) : std::string("/tmp");
  if (!tmpl.empty() && tmpl.back() != '/') {
    tmpl.push_back('/');
  }
  tmpl += "rex_mem_XXXXXX";
  int ret = mkstemp(tmpl.data());
  if (ret < 0) {
    return kFileMappingHandleInvalid;
  }
  unlink(tmpl.c_str());
  if (rex_ftruncate64(ret, static_cast<off_t>(length)) != 0) {
    close(ret);
    return kFileMappingHandleInvalid;
  }
  return static_cast<FileMappingHandle>(ret);
#else
  oflag |= O_CREAT;
  auto full_path = MakeShmName(path);
  int ret = shm_open(full_path.c_str(), oflag, 0777);
  if (ret < 0) {
    return kFileMappingHandleInvalid;
  }
  if (rex_ftruncate64(ret, static_cast<off_t>(length)) != 0) {
    close(ret);
    shm_unlink(full_path.c_str());
    return kFileMappingHandleInvalid;
  }
  return static_cast<FileMappingHandle>(ret);
#endif"""
        txt = txt.replace(old_shm, new_shm)

        txt = txt.replace(
            "#if !REX_PLATFORM_ANDROID\n  auto full_path = MakeShmName(path);\n  shm_unlink(full_path.c_str());\n#endif",
            "#if !REX_PLATFORM_ANDROID && !REX_PLATFORM_IOS\n  auto full_path = MakeShmName(path);\n  shm_unlink(full_path.c_str());\n#endif"
        )
        return txt
    patch_file(sdk_dir / "src/core/memory_posix.cpp", patch_memory_posix, "src/core/memory_posix.cpp (iOS vm_region_64, no MAP_JIT, TMPDIR backing)")

    # 10. src/core/fiber_posix.cpp: getcontext/makecontext/swapcontext are __IOS_PROHIBITED on iOS ARM64
    def patch_fiber_posix(txt: str) -> str:
        if "REX_PLATFORM_IOS" in txt:
            return txt
        ios_stub = """#if REX_PLATFORM_IOS
#include <rex/thread/fiber.h>
#include <rex/logging.h>
namespace rex::thread {
thread_local Fiber* Fiber::tls_current_ = nullptr;
Fiber* Fiber::ConvertCurrentThread() {
  auto* f = new Fiber();
  f->is_thread_fiber_ = true;
  tls_current_ = f;
  return f;
}
Fiber* Fiber::Create(size_t, void (*)(void*), void*) {
  REXLOG_WARN("rex::thread::Fiber::Create is not supported on iOS (ucontext prohibited)");
  return nullptr;
}
void Fiber::Trampoline() {}
void Fiber::SwitchTo(Fiber*) {
  REXLOG_WARN("rex::thread::Fiber::SwitchTo is not supported on iOS");
}
void Fiber::Destroy() {
  if (is_thread_fiber_) tls_current_ = nullptr;
  delete this;
}
}  // namespace rex::thread
#elif REX_PLATFORM_LINUX || REX_PLATFORM_MAC"""
        return txt.replace("#if REX_PLATFORM_LINUX || REX_PLATFORM_MAC", ios_stub, 1)
    patch_file(sdk_dir / "src/core/fiber_posix.cpp", patch_fiber_posix, "src/core/fiber_posix.cpp (iOS ucontext guard)")

    # 11. src/ui/windowed_app_context_sdl.cpp: use "uikit" video driver on iOS instead of "cocoa"
    def patch_ctx_sdl(txt: str) -> str:
        if 'requested_driver = "uikit"' in txt:
            return txt
        return txt.replace(
            '  if (requested_driver.empty()) {\n    requested_driver = "cocoa";\n  }',
            '  if (requested_driver.empty()) {\n#if REX_PLATFORM_IOS\n    requested_driver = "uikit";\n#else\n    requested_driver = "cocoa";\n#endif\n  }'
        )
    patch_file(sdk_dir / "src/ui/windowed_app_context_sdl.cpp", patch_ctx_sdl, "src/ui/windowed_app_context_sdl.cpp (uikit driver)")

    # 12. src/ui/windowed_app_main_sdl.cpp: iOS UIKit entry point via SDL_RunApp + Documents/args.txt
    def patch_main_sdl(txt: str) -> str:
        if "REX_PLATFORM_IOS" in txt:
            return txt
        old_main = """#else

int main(int argc, char* argv[]) {
  return RunWindowedApp(argc, argv);
}

#endif"""
        new_main = """#elif REX_PLATFORM_IOS

#include <SDL3/SDL_main.h>
#include <fstream>
#include <sstream>
#include <unistd.h>
#include <rex/filesystem.h>

static int iOSMain(int argc, char* argv[]) {
  std::vector<std::string> owned_args;
  if (argc > 0 && argv && argv[0]) {
    owned_args.emplace_back(argv[0]);
  } else {
    owned_args.emplace_back("ufc3");
  }
  for (int i = 1; i < argc; ++i) {
    if (argv[i]) owned_args.emplace_back(argv[i]);
  }

  const char* home = std::getenv("HOME");
  std::filesystem::path docs_dir;
  if (home && home[0]) {
    docs_dir = std::filesystem::path(home) / "Documents";
    std::error_code ec;
    std::filesystem::create_directories(docs_dir, ec);
    chdir(docs_dir.c_str());
  }

  // Load extra launch args from Documents/args.txt (or bundle args.txt fallback)
  std::filesystem::path args_file = docs_dir / "args.txt";
  std::error_code ec;
  if (!std::filesystem::exists(args_file, ec)) {
    args_file = rex::filesystem::GetExecutableFolder() / "args.txt";
  }
  if (std::filesystem::exists(args_file, ec)) {
    std::ifstream f(args_file);
    std::string line;
    while (std::getline(f, line)) {
      if (line.empty() || line[0] == '#') continue;
      std::istringstream iss(line);
      std::string tok;
      while (iss >> tok) {
        if (!tok.empty() && tok[0] == '#') break;
        owned_args.push_back(tok);
      }
    }
  }

  std::vector<char*> argv_ptrs;
  argv_ptrs.reserve(owned_args.size());
  for (auto& s : owned_args) {
    argv_ptrs.push_back(s.data());
  }
  return RunWindowedApp(static_cast<int>(argv_ptrs.size()), argv_ptrs.data());
}

int main(int argc, char* argv[]) {
  return SDL_RunApp(argc, argv, iOSMain, nullptr);
}

#else

int main(int argc, char* argv[]) {
  return RunWindowedApp(argc, argv);
}

#endif"""
        return txt.replace(old_main, new_main)
    patch_file(sdk_dir / "src/ui/windowed_app_main_sdl.cpp", patch_main_sdl, "src/ui/windowed_app_main_sdl.cpp (SDL_RunApp & Documents/args.txt)")

    # 13. src/ui/vulkan/vulkan_instance.cpp: prioritize bundled libMoltenVK.dylib on iOS
    def patch_vk_inst(txt: str) -> str:
        if "REX_PLATFORM_IOS" in txt:
            return txt
        old_block = """#if REX_PLATFORM_MAC
  const MacOSVulkanRuntimePaths macos_runtime_paths = DetectMacOSVulkanRuntimePaths();
  ConfigureMacOSVulkanEnvironment(macos_runtime_paths);

  std::vector<std::filesystem::path> loader_candidates = macos_runtime_paths.loader_candidates;"""
        new_block = """#if REX_PLATFORM_MAC
  const MacOSVulkanRuntimePaths macos_runtime_paths = DetectMacOSVulkanRuntimePaths();
  ConfigureMacOSVulkanEnvironment(macos_runtime_paths);

  std::vector<std::filesystem::path> loader_candidates;
#if REX_PLATFORM_IOS
  const auto exe_dir = rex::filesystem::GetExecutableFolder();
  if (!exe_dir.empty()) {
    loader_candidates.emplace_back(exe_dir / "libMoltenVK.dylib");
    loader_candidates.emplace_back(exe_dir / "Frameworks" / "MoltenVK.framework" / "MoltenVK");
  }
  loader_candidates.emplace_back("libMoltenVK.dylib");
#endif
  for (const auto& p : macos_runtime_paths.loader_candidates) {
    loader_candidates.push_back(p);
  }"""
        if "#include <rex/filesystem.h>" not in txt:
            txt = txt.replace("#include <rex/platform.h>", "#include <rex/platform.h>\n#include <rex/filesystem.h>")
        return txt.replace(old_block, new_block)
    patch_file(sdk_dir / "src/ui/vulkan/vulkan_instance.cpp", patch_vk_inst, "src/ui/vulkan/vulkan_instance.cpp (iOS libMoltenVK.dylib search)")

    # 12b. src/system/gpu_plugin_loader.cpp: resolve Frameworks/rexgpu_<name>.framework/rexgpu_<name> on iOS
    def patch_gpu_loader(txt: str) -> str:
        if "rexgpu_xenos.framework" in txt:
            return txt
        needle = "  auto path = rex::filesystem::GetExecutableFolder() / PluginFileName(name);"
        repl = (
            "  auto path = rex::filesystem::GetExecutableFolder() / PluginFileName(name);\n"
            "#if defined(__APPLE__)\n"
            "  if (!std::filesystem::exists(path)) {\n"
            "    std::string fw_name = std::string(\"rexgpu_\") + std::string(name);\n"
            "    auto fw_path = rex::filesystem::GetExecutableFolder() / \"Frameworks\" / (fw_name + \".framework\") / fw_name;\n"
            "    if (std::filesystem::exists(fw_path)) {\n"
            "      path = fw_path;\n"
            "    }\n"
            "  }\n"
            "#endif"
        )
        return txt.replace(needle, repl, 1)
    patch_file(sdk_dir / "src/system/gpu_plugin_loader.cpp", patch_gpu_loader, "src/system/gpu_plugin_loader.cpp (iOS framework path)")


# ==============================================================================
# PART 2: UFC3ReX POSIX / iOS Compatibility Patches
# ==============================================================================
WIN32_COMPAT_H = r'''#pragma once
#if !defined(_WIN32) && !defined(__OBJC__)

#include <cstdint>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <dlfcn.h>
#include <pthread.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <mach/vm_region.h>
#endif

#ifndef _byteswap_ushort
#define _byteswap_ushort(x) __builtin_bswap16(x)
#endif
#ifndef _byteswap_ulong
#define _byteswap_ulong(x) __builtin_bswap32(x)
#endif
#ifndef _byteswap_uint64
#define _byteswap_uint64(x) __builtin_bswap64(x)
#endif

using BYTE = uint8_t;
using USHORT = uint16_t;
using DWORD = uint32_t;
using ULONG = uint32_t;
using LONG = int32_t;
using ULONGLONG = uint64_t;
using BOOL = int;
using HANDLE = void*;
using HMODULE = void*;
using HWND = void*;
using PVOID = void*;
using LPVOID = void*;
using LPCVOID = const void*;
using SIZE_T = size_t;
using WPARAM = uintptr_t;
using LPARAM = intptr_t;
using WNDENUMPROC = BOOL (*)(HWND, LPARAM);

#ifndef CALLBACK
#define CALLBACK
#endif
#ifndef WM_CLOSE
#define WM_CLOSE 0x0010
#endif

#ifndef TRUE
#define TRUE 1
#endif
#ifndef FALSE
#define FALSE 0
#endif
#ifndef MAX_PATH
#define MAX_PATH 260
#endif
#ifndef INVALID_HANDLE_VALUE
#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)
#endif
#ifndef MEM_COMMIT
#define MEM_COMMIT 0x1000
#endif
#ifndef PAGE_NOACCESS
#define PAGE_NOACCESS 0x01
#endif
#ifndef PAGE_READONLY
#define PAGE_READONLY 0x02
#endif
#ifndef PAGE_READWRITE
#define PAGE_READWRITE 0x04
#endif
#ifndef PAGE_WRITECOPY
#define PAGE_WRITECOPY 0x08
#endif
#ifndef PAGE_EXECUTE_READ
#define PAGE_EXECUTE_READ 0x20
#endif
#ifndef PAGE_EXECUTE_READWRITE
#define PAGE_EXECUTE_READWRITE 0x40
#endif
#ifndef PAGE_GUARD
#define PAGE_GUARD 0x100
#endif

struct FILETIME {
  DWORD dwLowDateTime;
  DWORD dwHighDateTime;
};

struct MEMORY_BASIC_INFORMATION {
  void* BaseAddress;
  void* AllocationBase;
  DWORD AllocationProtect;
  SIZE_T RegionSize;
  DWORD State;
  DWORD Protect;
  DWORD Type;
};

inline uint64_t GetTickCount64() {
  struct timespec ts{};
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return static_cast<uint64_t>(ts.tv_sec) * 1000ull + static_cast<uint64_t>(ts.tv_nsec) / 1000000ull;
}

inline void Sleep(DWORD ms) {
  usleep(static_cast<useconds_t>(ms) * 1000u);
}

inline DWORD GetCurrentProcessId() {
  return static_cast<DWORD>(getpid());
}

inline DWORD GetCurrentThreadId() {
  uint64_t tid = 0;
#if defined(__APPLE__)
  pthread_threadid_np(nullptr, &tid);
#else
  tid = reinterpret_cast<uintptr_t>(pthread_self());
#endif
  return static_cast<DWORD>(tid);
}

inline HMODULE GetModuleHandleA(const char*) { return nullptr; }
inline HMODULE GetModuleHandleW(const wchar_t*) { return nullptr; }
inline void* GetProcAddress(HMODULE, const char* name) {
  return dlsym(RTLD_DEFAULT, name);
}
inline BOOL CloseHandle(HANDLE) { return TRUE; }
inline HANDLE GetCurrentProcess() { return nullptr; }
inline BOOL GetProcessTimes(HANDLE, FILETIME* c, FILETIME* e, FILETIME* k, FILETIME* u) {
  if (c) *c = {};
  if (e) *e = {};
  if (k) *k = {};
  if (u) *u = {};
  return FALSE;
}
inline void GetSystemTimeAsFileTime(FILETIME* ft) {
  if (ft) *ft = {};
}
inline DWORD GetWindowThreadProcessId(HWND, DWORD* pid) {
  if (pid) *pid = 0;
  return 0;
}
inline BOOL IsWindowVisible(HWND) { return FALSE; }
inline BOOL PostMessageW(HWND, unsigned int, WPARAM, LPARAM) { return FALSE; }
inline BOOL EnumWindows(WNDENUMPROC, LPARAM) { return TRUE; }
inline USHORT RtlCaptureStackBackTrace(ULONG, ULONG, PVOID*, ULONG*) { return 0; }
inline PVOID AddVectoredExceptionHandler(ULONG, void*) { return nullptr; }
inline ULONG RemoveVectoredExceptionHandler(PVOID) { return 0; }
inline int localtime_s(struct tm* out, const time_t* t) {
  return (out && t && localtime_r(t, out)) ? 0 : 1;
}
inline int gmtime_s(struct tm* out, const time_t* t) {
  return (out && t && gmtime_r(t, out)) ? 0 : 1;
}
inline const wchar_t* GetCommandLineW() { return L""; }
inline const char* GetCommandLineA() { return ""; }

inline SIZE_T VirtualQuery(LPCVOID lpAddress, MEMORY_BASIC_INFORMATION* lpBuffer, SIZE_T dwLength) {
  if (!lpBuffer || dwLength < sizeof(MEMORY_BASIC_INFORMATION)) return 0;
  std::memset(lpBuffer, 0, sizeof(MEMORY_BASIC_INFORMATION));
#if defined(__APPLE__)
  vm_address_t addr = reinterpret_cast<vm_address_t>(lpAddress);
  vm_size_t size = 0;
  vm_region_basic_info_data_64_t info{};
  mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
  mach_port_t obj = MACH_PORT_NULL;
  kern_return_t kr = vm_region_64(mach_task_self(), &addr, &size, VM_REGION_BASIC_INFO_64,
                                  reinterpret_cast<vm_region_info_t>(&info), &count, &obj);
  if (kr != KERN_SUCCESS || addr > reinterpret_cast<vm_address_t>(lpAddress)) {
    return 0;
  }
  lpBuffer->BaseAddress = reinterpret_cast<void*>(addr);
  lpBuffer->RegionSize = static_cast<SIZE_T>(size);
  lpBuffer->State = MEM_COMMIT;
  if ((info.protection & (VM_PROT_READ | VM_PROT_WRITE)) == (VM_PROT_READ | VM_PROT_WRITE)) {
    lpBuffer->Protect = PAGE_READWRITE;
  } else if (info.protection & VM_PROT_READ) {
    lpBuffer->Protect = PAGE_READONLY;
  } else {
    lpBuffer->Protect = PAGE_NOACCESS;
  }
  return sizeof(MEMORY_BASIC_INFORMATION);
#else
  (void)lpAddress;
  return 0;
#endif
}

#endif  // !defined(_WIN32)
'''


def patch_ufc3_game(game_dir: pathlib.Path) -> None:
    print(f"\n=== Patching UFC3ReX at {game_dir} ===")
    src_dir = game_dir / "src"
    if not src_dir.exists():
        print(f"[SKIP] {src_dir} not found")
        return

    # 1. Write win32_compat_ios.h
    compat_h = src_dir / "win32_compat_ios.h"
    compat_h.write_text(WIN32_COMPAT_H, encoding="utf-8")
    print(f"[CREATED] {compat_h}")

    # 2. Force-include win32_compat_ios.h on non-Windows in CMakeLists.txt
    def patch_game_cm(txt: str) -> str:
        if "win32_compat_ios.h" in txt:
            return txt
        snippet = """
if(NOT WIN32)
    target_compile_options(ufc3 PRIVATE -include "${CMAKE_CURRENT_SOURCE_DIR}/src/win32_compat_ios.h")
endif()
if(APPLE AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/MiaoLauncher.mm")
    enable_language(OBJCXX)
    target_sources(ufc3 PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src/MiaoLauncher.mm")
    set_source_files_properties("${CMAKE_CURRENT_SOURCE_DIR}/src/MiaoLauncher.mm" PROPERTIES
        COMPILE_FLAGS "-fobjc-arc")
    target_link_libraries(ufc3 PRIVATE "-framework UniformTypeIdentifiers")
endif()
"""
        return txt.replace(
            "rexglue_setup_target(ufc3 GPU_PLUGINS xenos)",
            "rexglue_setup_target(ufc3 GPU_PLUGINS xenos)" + snippet
        )
    patch_file(game_dir / "CMakeLists.txt", patch_game_cm, "UFC3ReX CMakeLists.txt (force-include win32_compat_ios.h)")

    # 3. Replace bare #include <windows.h> in top-level src/*.h with guarded include
    for hdr in sorted(src_dir.glob("*.h")):
        if hdr.name == "win32_compat_ios.h":
            continue
        txt = hdr.read_text(encoding="utf-8", errors="ignore")
        if "#include <windows.h>" in txt and "win32_compat_ios.h" not in txt:
            new_txt = txt.replace(
                "#include <windows.h>",
                '#if defined(_WIN32)\n#include <windows.h>\n#else\n#include "win32_compat_ios.h"\n#endif'
            )
            for win_inc in ("<tlhelp32.h>", "<dbghelp.h>", "<mfapi.h>", "<mfidl.h>", "<mfreadwrite.h>", "<xaudio2.h>"):
                new_txt = new_txt.replace(
                    f"#include {win_inc}",
                    f"#if defined(_WIN32)\n#include {win_inc}\n#endif"
                )
            if new_txt != txt:
                hdr.write_text(new_txt, encoding="utf-8")
                print(f"[PATCHED] Guarded Windows headers in {hdr.name}")

    # 4a. config_check.h: skip Windows GetModuleFileNameW / MessageBoxW check on non-Windows
    def patch_config_check(txt: str) -> str:
        if "#if !defined(_WIN32)" in txt:
            return txt
        stub = """#pragma once
#if !defined(_WIN32)
namespace ufc3_config_check {
inline void LogConfigCheck() {}
}  // namespace ufc3_config_check
#else
"""
        return stub + txt.replace("#pragma once", "", 1) + "\n#endif\n"
    patch_file(src_dir / "config_check.h", patch_config_check, "UFC3ReX src/config_check.h (non-Win32 no-op)")

    # 4b. music_player.h: Windows Media Foundation + XAudio2; provide matching MusicPlayer stub on non-Windows
    def patch_music_player(txt: str) -> str:
        if "#if !defined(_WIN32)" in txt:
            return txt
        stub = """#pragma once
#if !defined(_WIN32)
#include <filesystem>
namespace ufc3_music {
class MusicPlayer {
 public:
  static MusicPlayer& Get() {
    static MusicPlayer player;
    return player;
  }
  template <typename... Args>
  bool Play(Args&&...) { return false; }
  void Stop(float = 0.0f) {}
  void Pause(bool) {}
  bool IsPlaying() const { return false; }
  void SetVolume(float) {}
};
}  // namespace ufc3_music
#else
"""
        return stub + txt.replace("#pragma once", "", 1) + "\n#endif\n"
    patch_file(src_dir / "music_player.h", patch_music_player, "UFC3ReX src/music_player.h (non-Win32 stub)")

    # 4c. perf_probe.h: uses DbgHelp + CreateToolhelp32Snapshot; no-op on non-Windows
    def patch_perf_probe(txt: str) -> str:
        if "#if !defined(_WIN32)" in txt:
            return txt
        return "#pragma once\n#if !defined(_WIN32)\n// perf_probe is Windows-only diagnostic\n#else\n" + txt.replace("#pragma once", "", 1) + "\n#endif\n"
    patch_file(src_dir / "perf_probe.h", patch_perf_probe, "UFC3ReX src/perf_probe.h (non-Win32 no-op)")

    # 4d. anim_probe.h: uses CreateToolhelp32Snapshot / SuspendThread / DR registers; no-op stub on non-Windows
    def patch_anim_probe(txt: str) -> str:
        if "#if !defined(_WIN32)" in txt:
            return txt
        stub = """#pragma once
#if !defined(_WIN32)
#include <array>
#include <cstdint>
namespace ufc3_anim_probe {
struct Hit {
  uint64_t rip = 0;
  uint32_t n = 0;
  uint32_t slot_bits = 0;
};
inline void* g_veh = nullptr;
inline void* Handler = nullptr;
inline uint32_t g_watch_va[4] = {};
inline std::array<Hit, 1> g_hits{};
inline void SetWatchpoints(const uint64_t*, int) {}
inline void ReportWriters() {}
inline void Frame(uint8_t*) {}
}  // namespace ufc3_anim_probe
#else
"""
        return stub + txt.replace("#pragma once", "", 1) + "\n#endif\n"
    patch_file(src_dir / "anim_probe.h", patch_anim_probe, "UFC3ReX src/anim_probe.h (non-Win32 stub)")

    # 4e. career_reveal.h: GetWindowsDirectoryW font lookup -> guard entire ConfigureFonts body on non-Windows
    def patch_career_reveal(txt: str) -> str:
        if "#if !defined(_WIN32)" in txt:
            return txt
        sig = "inline void ConfigureFonts(ImFontAtlas* atlas) {"
        end_marker = "// ReXApp::OnCreateDialogs."
        i1 = txt.find(sig)
        i2 = txt.find(end_marker)
        if i1 != -1 and i2 != -1:
            brace_end = txt.rfind("}", i1, i2)
            if brace_end != -1:
                body = txt[i1 + len(sig):brace_end]
                wrapped = (
                    sig + "\n#if !defined(_WIN32)\n  (void)atlas;\n  return;\n#else"
                    + body + "#endif\n}"
                )
                return txt[:i1] + wrapped + txt[brace_end + 1:]
        return txt
    patch_file(src_dir / "career_reveal.h", patch_career_reveal, "UFC3ReX src/career_reveal.h (guard ConfigureFonts)")

    # 4g. shader_patch.h: strip MSVC __try / __except SEH on non-Windows
    def patch_shader_patch(txt: str) -> str:
        if "#if defined(_WIN32)" in txt and "__try" in txt and "EXCEPTION_EXECUTE_HANDLER" in txt:
            if "// iOS SEH guarded" in txt:
                return txt
        txt = txt.replace(
            "  __try {",
            "#if defined(_WIN32)  // iOS SEH guarded\n  __try {\n#endif"
        )
        txt = txt.replace(
            "  } __except (EXCEPTION_EXECUTE_HANDLER) {\n    return false;\n  }",
            "#if defined(_WIN32)\n  } __except (EXCEPTION_EXECUTE_HANDLER) {\n    return false;\n  }\n#endif"
        )
        return txt
    patch_file(src_dir / "shader_patch.h", patch_shader_patch, "UFC3ReX src/shader_patch.h (guard MSVC __try/__except)")

    # 4f. save_guard.h: Win32 CreateFileW/FlushFileBuffers/ReadFile heavy; provide clean POSIX stub on non-Windows
    def patch_save_guard(txt: str) -> str:
        if "#if !defined(_WIN32)" in txt:
            return txt
        stub = """#pragma once
#if !defined(_WIN32)
#include <rex/cvar.h>
REXCVAR_DEFINE_INT32(ufc3_save_close_wait_ms, 5000, "ufc3", "Max ms to wait for save on close");
namespace ufc3_save {
inline bool SaveInProgress() { return false; }
inline bool WaitForSaves(int) { return true; }
}  // namespace ufc3_save
#else
"""
        return stub + txt.replace("#pragma once", "", 1) + "\n#endif\n"
    patch_file(src_dir / "save_guard.h", patch_save_guard, "UFC3ReX src/save_guard.h (non-Win32 stub)")

    # 4h. legacy_roster.h: Apple libc++ file_time_type::rep is __int128_t, cast to long long for std::to_string
    def patch_legacy_roster(txt: str) -> str:
        old = "std::to_string(e.last_write_time(e2).time_since_epoch().count())"
        new = "std::to_string(static_cast<long long>(e.last_write_time(e2).time_since_epoch().count()))"
        return txt.replace(old, new)
    patch_file(src_dir / "legacy_roster.h", patch_legacy_roster, "UFC3ReX src/legacy_roster.h (cast file_time_type::rep for libc++)")

    # 5. ufc3_app.h: default ufc3_renderer to "emulated" on iOS & use writable $HOME/Documents for userdata/cache
    def patch_ufc3_app(txt: str) -> str:
        if "REX_PLATFORM_IOS" in txt:
            return txt
        txt = txt.replace(
            'REXCVAR_DEFINE_STRING(ufc3_renderer, "native", "ufc3",',
            '#if defined(REX_PLATFORM_IOS)\nREXCVAR_DEFINE_STRING(ufc3_renderer, "emulated", "ufc3",\n#else\nREXCVAR_DEFINE_STRING(ufc3_renderer, "native", "ufc3",\n#endif'
        )
        old_paths = """    if (rex::cvar::GetFlagByName("user_data_root").empty() &&
        !std::filesystem::is_directory(exe_dir / ".." / "saves", ec)) {
      bool cache_was_default = paths.cache_root == paths.user_data_root / "cache";
      paths.user_data_root = exe_dir / "userdata";
      if (cache_was_default) paths.cache_root = paths.user_data_root / "cache";
    }"""
        new_paths = """#if defined(REX_PLATFORM_IOS)
    const char* ios_home = std::getenv("HOME");
    std::filesystem::path writable_root = (ios_home && ios_home[0])
        ? (std::filesystem::path(ios_home) / "Documents")
        : exe_dir;
    if (rex::cvar::GetFlagByName("user_data_root").empty()) {
      bool cache_was_default = paths.cache_root == paths.user_data_root / "cache";
      paths.user_data_root = writable_root / "userdata";
      if (cache_was_default) paths.cache_root = paths.user_data_root / "cache";
    }
    if (paths.game_data_root.empty() && std::filesystem::is_directory(writable_root / "assets", ec)) {
      paths.game_data_root = writable_root / "assets";
    }
#else
    if (rex::cvar::GetFlagByName("user_data_root").empty() &&
        !std::filesystem::is_directory(exe_dir / ".." / "saves", ec)) {
      bool cache_was_default = paths.cache_root == paths.user_data_root / "cache";
      paths.user_data_root = exe_dir / "userdata";
      if (cache_was_default) paths.cache_root = paths.user_data_root / "cache";
    }
#endif"""
        txt = txt.replace(old_paths, new_paths)
        return txt
    patch_file(src_dir / "ufc3_app.h", patch_ufc3_app, "UFC3ReX src/ufc3_app.h (iOS emulated renderer & writable Documents)")

    # 6. main.cpp: define the 3 symbols normally provided by native/reblue when UFC3_NATIVE_RENDERER=OFF
    def patch_main_cpp(txt: str) -> str:
        if "g_ufc_reel_start_ms" in txt:
            return txt
        stub = """
#if !defined(UFC3_NATIVE_HOOKS)
REXCVAR_DEFINE_BOOL(ufc3_knuckle_trace, false, "ufc3", "Stub for non-native renderer build");
std::atomic<uint64_t> g_ufc_reel_start_ms{0};
std::atomic<uint64_t> g_ufc_reel_len_ms{0};
#endif
"""
        return txt + stub
    patch_file(src_dir / "main.cpp", patch_main_cpp, "UFC3ReX src/main.cpp (define 3 non-native linker symbols)")


def patch_sdk_install_launcher(sdk_install_dir: pathlib.Path) -> None:
    """Update installed share/rexglue/windowed_app_main_sdl.cpp to launch MiaoLauncher & log to miaoufc3.log."""
    sdl_main = sdk_install_dir / "share" / "rexglue" / "windowed_app_main_sdl.cpp"
    if not sdl_main.exists():
        print(f"[SKIP] {sdl_main} not found")
        return

    def patch_ios_main(src: str) -> str:
        if "MiaoRunApp" in src:
            return src
        marker = 'extern "C" void MiaoLauncherShowAndWait'
        i1 = src.find(marker)
        if i1 == -1:
            marker = "static int iOSMain(int argc, char* argv[]) {"
            i1 = src.find(marker)
        end_marker = "#else"
        i2 = src.find(end_marker, i1) if i1 != -1 else -1
        if i1 == -1 or i2 == -1:
            print("[WARN] Could not locate iOSMain/main block in windowed_app_main_sdl.cpp")
            return src
        new_ios_main = r"""extern "C" void MiaoLauncherShowAndWait(const char* docs_dir_utf8, const char* last_error_utf8);
extern "C" int MiaoRunApp(int argc, char* argv[], int (*main_fn)(int, char**));

static int iOSMain(int argc, char* argv[]) {
  const char* home = std::getenv("HOME");
  std::filesystem::path docs_dir;
  if (home && home[0]) {
    docs_dir = std::filesystem::path(home) / "Documents";
  } else {
    docs_dir = rex::filesystem::GetExecutableFolder();
  }
  std::error_code ec;
  std::filesystem::create_directories(docs_dir / "assets", ec);
  std::filesystem::create_directories(docs_dir / "mods", ec);
  std::filesystem::create_directories(docs_dir / "userdata" / "cache", ec);
  chdir(docs_dir.c_str());

  // Redirect stdout/stderr directly to Documents/miaoufc3.log so users can read/share it in Files & Launcher
  std::filesystem::path log_file = docs_dir / "miaoufc3.log";
  std::freopen(log_file.c_str(), "a", stdout);
  std::freopen(log_file.c_str(), "a", stderr);
  std::setvbuf(stdout, nullptr, _IOLBF, 0);
  std::setvbuf(stderr, nullptr, _IONBF, 0);
  std::fprintf(stdout, "\n=== Miao UFC3 iOS Launch (Port by Miaomiaocutene) ===\n");
  std::fflush(stdout);

  std::string last_error;
  while (true) {
    MiaoLauncherShowAndWait(docs_dir.c_str(), last_error.empty() ? nullptr : last_error.c_str());

    std::vector<std::string> owned_args;
    if (argc > 0 && argv && argv[0]) {
      owned_args.emplace_back(argv[0]);
    } else {
      owned_args.emplace_back("ufc3");
    }
    for (int i = 1; i < argc; ++i) {
      if (argv[i]) owned_args.emplace_back(argv[i]);
    }

    std::filesystem::path args_file = docs_dir / "args.txt";
    if (!std::filesystem::exists(args_file, ec)) {
      args_file = rex::filesystem::GetExecutableFolder() / "args.txt";
    }
    bool has_log_arg = false;
    if (std::filesystem::exists(args_file, ec)) {
      std::ifstream f(args_file);
      std::string line;
      while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream iss(line);
        std::string tok;
        while (iss >> tok) {
          if (!tok.empty() && tok[0] == '#') break;
          if (tok.rfind("--log_file=", 0) == 0) has_log_arg = true;
          owned_args.push_back(tok);
        }
      }
    }
    if (!has_log_arg) {
      owned_args.push_back(std::string("--log_file=") + log_file.string());
    }

    std::vector<char*> argv_ptrs;
    argv_ptrs.reserve(owned_args.size());
    for (auto& s : owned_args) {
      argv_ptrs.push_back(s.data());
    }

    std::fprintf(stdout, "[MiaoLauncher] Starting UFC3 with %zu args...\n", argv_ptrs.size());
    std::fflush(stdout);
    SDL_SetMainReady();
    int rc = RunWindowedApp(static_cast<int>(argv_ptrs.size()), argv_ptrs.data());
    std::fprintf(stdout, "[MiaoLauncher] RunWindowedApp returned %d\n", rc);
    std::fflush(stdout);

    if (rc == 0) {
      return 0;
    }
    last_error = "Engine exited with code " + std::to_string(rc) +
                 ". Open miaoufc3.log tab to view details (or check assets/default.xex).";
  }
}

int main(int argc, char* argv[]) {
  return MiaoRunApp(argc, argv, iOSMain);
}

"""
        return src[:i1] + new_ios_main + src[i2:]

    patch_file(sdl_main, patch_ios_main, "Installed SDK windowed_app_main_sdl.cpp (MiaoLauncher + miaoufc3.log)")


def main() -> int:
    ap = argparse.ArgumentParser(description="Apply iOS ARM64 patches to ReXGlue SDK and UFC3ReX")
    ap.add_argument("--sdk", type=pathlib.Path, help="Path to rexglue-sdk checkout")
    ap.add_argument("--sdk-install", type=pathlib.Path, help="Path to installed ios-arm64 rexglue-sdk prefix")
    ap.add_argument("--game", type=pathlib.Path, help="Path to UFC3ReX checkout")
    args = ap.parse_args()

    if not args.sdk and not args.game and not args.sdk_install:
        ap.error("Provide --sdk, --sdk-install, and/or --game")

    if args.sdk:
        patch_rexglue_sdk(args.sdk)
    if args.sdk_install:
        patch_sdk_install_launcher(args.sdk_install)
    if args.game:
        patch_ufc3_game(args.game)
    print("\n=== All iOS patches applied successfully! ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
