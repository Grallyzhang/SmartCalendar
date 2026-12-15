#include "flutter_window.h"

#include <shobjidl.h>
#include <windows.h>

#include <algorithm>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int length = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1,
                                         nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring utf16(length, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, utf16.data(), length);
  utf16.pop_back();
  return utf16;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  ConfigureTaskbarChannel();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ConfigureTaskbarChannel() {
  taskbar_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "smart_calendar/taskbar",
          &flutter::StandardMethodCodec::GetInstance());

  HRESULT hr = CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER,
                                IID_ITaskbarList3,
                                reinterpret_cast<void**>(&taskbar_list_));
  if (SUCCEEDED(hr) && taskbar_list_) {
    taskbar_list_->HrInit();
  }

  taskbar_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "isForegroundFullscreen") {
      const HWND foreground = GetForegroundWindow();
      bool fullscreen = false;
      if (foreground != nullptr && foreground != GetHandle() &&
          !IsIconic(foreground)) {
        const HMONITOR monitor =
            MonitorFromWindow(foreground, MONITOR_DEFAULTTONEAREST);
        MONITORINFO monitor_info = {sizeof(MONITORINFO)};
        RECT window_rect;
        if (GetWindowRect(foreground, &window_rect) &&
            GetMonitorInfo(monitor, &monitor_info)) {
          const RECT& bounds = monitor_info.rcMonitor;
          fullscreen = window_rect.left <= bounds.left &&
                       window_rect.top <= bounds.top &&
                       window_rect.right >= bounds.right &&
                       window_rect.bottom >= bounds.bottom;
        }
      }
      result->Success(flutter::EncodableValue(fullscreen));
      return;
    }
    if (!taskbar_list_ || !GetHandle()) {
      result->Success();
      return;
    }
    if (call.method_name() == "clear") {
      taskbar_list_->SetProgressState(GetHandle(), TBPF_NOPROGRESS);
      taskbar_list_->SetThumbnailTooltip(GetHandle(), L"智能日历");
      result->Success();
      return;
    }
    if (call.method_name() != "update" || !call.arguments()) {
      result->Error("invalid_method", "Unsupported taskbar method");
      return;
    }

    const auto* arguments =
        std::get_if<flutter::EncodableMap>(call.arguments());
    if (!arguments) {
      result->Error("invalid_arguments", "Expected an argument map");
      return;
    }
    const auto tooltip = arguments->find(flutter::EncodableValue("tooltip"));
    const auto progress = arguments->find(flutter::EncodableValue("progress"));
    const auto state = arguments->find(flutter::EncodableValue("state"));
    if (tooltip == arguments->end() || progress == arguments->end() ||
        state == arguments->end()) {
      result->Error("invalid_arguments", "Missing taskbar properties");
      return;
    }

    const auto* tooltip_text = std::get_if<std::string>(&tooltip->second);
    const auto* progress_value = std::get_if<double>(&progress->second);
    const auto* state_text = std::get_if<std::string>(&state->second);
    if (!tooltip_text || !progress_value || !state_text) {
      result->Error("invalid_arguments", "Invalid taskbar property types");
      return;
    }

    std::wstring wide_tooltip = Utf16FromUtf8(*tooltip_text);
    if (wide_tooltip.length() > 259) wide_tooltip.resize(259);
    taskbar_list_->SetThumbnailTooltip(GetHandle(), wide_tooltip.c_str());

    TBPFLAG progress_state = TBPF_NOPROGRESS;
    if (*state_text == "normal") {
      progress_state = TBPF_NORMAL;
    } else if (*state_text == "paused") {
      progress_state = TBPF_PAUSED;
    } else if (*state_text == "error") {
      progress_state = TBPF_ERROR;
    } else if (*state_text == "indeterminate") {
      progress_state = TBPF_INDETERMINATE;
    }
    taskbar_list_->SetProgressState(GetHandle(), progress_state);
    if (progress_state != TBPF_NOPROGRESS &&
        progress_state != TBPF_INDETERMINATE) {
      const auto completed = static_cast<ULONGLONG>(
          std::clamp(*progress_value, 0.0, 1.0) * 1000.0);
      taskbar_list_->SetProgressValue(GetHandle(), completed, 1000);
    }
    result->Success();
  });
}

void FlutterWindow::OnDestroy() {
  taskbar_channel_ = nullptr;
  if (taskbar_list_) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
