#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <sddl.h>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Retrieves the Windows security identifier (SID) string for the current user.
// Returns a stable, canonical string such as "S-1-5-21-..." used to scope locks
// per Windows user profile without relying on mutable usernames or file paths.
std::wstring GetCurrentUserSidString() {
  HANDLE token_handle = nullptr;
  if (!::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token_handle)) {
    return L"DEFAULT_USER";
  }

  DWORD required_size = 0;
  ::GetTokenInformation(token_handle, TokenUser, nullptr, 0, &required_size);
  if (::GetLastError() != ERROR_INSUFFICIENT_BUFFER || required_size == 0) {
    ::CloseHandle(token_handle);
    return L"DEFAULT_USER";
  }

  std::vector<BYTE> buffer(required_size);
  PTOKEN_USER token_user = reinterpret_cast<PTOKEN_USER>(buffer.data());
  std::wstring sid_string = L"DEFAULT_USER";
  if (::GetTokenInformation(token_handle, TokenUser, token_user, required_size, &required_size)) {
    LPWSTR raw_sid = nullptr;
    if (::ConvertSidToStringSidW(token_user->User.Sid, &raw_sid)) {
      sid_string = raw_sid;
      ::LocalFree(raw_sid);
    }
  }
  ::CloseHandle(token_handle);
  return sid_string;
}

// Attempts to acquire the single-instance mutex scoped to the current user's profile.
// Enforces cross-session exclusion via the Global\ kernel namespace with restricted DACL.
// STRICT FAIL-CLOSED: Zero fallback to session-local namespace to guarantee that
// two Windows sessions sharing the same roaming AppData store cannot run concurrently.
HANDLE AcquireSingleInstanceMutex(std::wstring& out_mutex_name, bool& out_already_running) {
  out_already_running = false;

  // Fault-injection test hook for automated verification of fail-closed behavior:
  // If THREADSTOCK_SIMULATE_LOCK_FAILURE is set to "1", simulate kernel acquisition failure.
  wchar_t env_buf[16] = {0};
  if (::GetEnvironmentVariableW(L"THREADSTOCK_SIMULATE_LOCK_FAILURE", env_buf, 16) > 0) {
    if (wcscmp(env_buf, L"1") == 0) {
      out_mutex_name = L"SIMULATED_FAILURE";
      return nullptr;
    }
  }

  const std::wstring user_sid = GetCurrentUserSidString();
  const std::wstring global_name = L"Global\\ThreadStock_App_Instance_" + user_sid;
  out_mutex_name = global_name;

  // Build Security Descriptor: Grant Generic All (Full Control) strictly to
  // Local System (S-1-5-18) and the calling user SID.
  // This prevents unprivileged cross-user denial-of-service or hijacking.
  std::wstring sddl = L"D:(A;;GA;;;S-1-5-18)(A;;GA;;;" + user_sid + L")";
  PSECURITY_DESCRIPTOR p_sd = nullptr;
  SECURITY_ATTRIBUTES sa;
  sa.nLength = sizeof(SECURITY_ATTRIBUTES);
  sa.bInheritHandle = FALSE;
  sa.lpSecurityDescriptor = nullptr;

  if (::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &p_sd, nullptr)) {
    sa.lpSecurityDescriptor = p_sd;
  }

  HANDLE mutex = ::CreateMutexW(sa.lpSecurityDescriptor ? &sa : nullptr, TRUE, global_name.c_str());
  DWORD error = ::GetLastError();

  if (p_sd != nullptr) {
    ::LocalFree(p_sd);
  }

  if (mutex == nullptr) {
    // FAIL-CLOSED: Do not fall back to Local\. If the global guard cannot be established,
    // we refuse to run to avoid uncoordinated writes against the shared pending-operations store.
    return nullptr;
  }

  if (error == ERROR_ALREADY_EXISTS) {
    out_already_running = true;
  }

  return mutex;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Enforce native Windows single-instance guard BEFORE initializing Flutter, COM, or POS state.
  bool already_running = false;
  std::wstring mutex_name;
  HANDLE instance_mutex = AcquireSingleInstanceMutex(mutex_name, already_running);

  if (already_running) {
    // A ThreadStock process is already active for this Windows user profile.
    // Bring the existing application window to foreground.
    HWND existing_hwnd = ::FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", L"ThreadStock");
    if (existing_hwnd != nullptr) {
      if (::IsIconic(existing_hwnd)) {
        ::ShowWindow(existing_hwnd, SW_RESTORE);
      } else {
        ::ShowWindow(existing_hwnd, SW_SHOW);
      }
      ::SetForegroundWindow(existing_hwnd);
    }
    if (instance_mutex != nullptr) {
      ::CloseHandle(instance_mutex);
    }
    // Fail closed: Exit immediately without initializing Dart, POS session, or dispatching financial RPCs.
    return ERROR_ALREADY_EXISTS; // Code 183
  }

  if (instance_mutex == nullptr) {
    // Security failure: Could not acquire exclusive global process lock.
    // Check if running in automated test mode (skip GUI dialog if simulated or headless)
    wchar_t test_mode[16] = {0};
    bool is_test = (::GetEnvironmentVariableW(L"THREADSTOCK_SIMULATE_LOCK_FAILURE", test_mode, 16) > 0);
    if (!is_test) {
      ::MessageBoxW(
          nullptr,
          L"ThreadStock could not establish exclusive application safety lock in the Global namespace. "
          L"Application startup aborted to prevent financial storage corruption.",
          L"ThreadStock Financial Safety Guard",
          MB_ICONERROR | MB_OK);
    }
    // Fail closed with ERROR_ACCESS_DENIED (Code 5)
    return ERROR_ACCESS_DENIED;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  int screen_width = GetSystemMetrics(SM_CXSCREEN);
  int screen_height = GetSystemMetrics(SM_CYSCREEN);
  int origin_x = (screen_width > 1440) ? (screen_width - 1440) / 2 : 10;
  int origin_y = (screen_height > 900) ? (screen_height - 900) / 2 : 10;
  Win32Window::Point origin(origin_x, origin_y);
  Win32Window::Size size(1440, 900);
  if (!window.Create(L"ThreadStock", origin, size)) {
    if (instance_mutex != nullptr) {
      ::ReleaseMutex(instance_mutex);
      ::CloseHandle(instance_mutex);
    }
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();

  // Release the exclusive single-instance guard upon normal shutdown.
  if (instance_mutex != nullptr) {
    ::ReleaseMutex(instance_mutex);
    ::CloseHandle(instance_mutex);
    instance_mutex = nullptr;
  }

  return EXIT_SUCCESS;
}
