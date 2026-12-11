#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <string>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <objbase.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf16FromUtf8(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  const int size = ::MultiByteToWideChar(
      CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
      static_cast<int>(text.size()), nullptr, 0);
  if (size <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(size), L'\0');
  if (::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
                            static_cast<int>(text.size()), &wide[0], size) <= 0) {
    return std::wstring();
  }
  return wide;
}

std::wstring NormalizeSlashes(std::wstring path) {
  std::replace(path.begin(), path.end(), L'/', L'\\');
  return path;
}

// IFileOperation accepts the \\?\ prefix. SHFileOperation does not, so the
// fallback below keeps the plain path and only runs under MAX_PATH.
std::wstring ExtendedPath(const std::wstring& path) {
  if (path.rfind(L"\\\\?\\", 0) == 0) {
    return path;
  }
  if (path.size() < MAX_PATH) {
    return path;
  }
  if (path.rfind(L"\\\\", 0) == 0) {
    return L"\\\\?\\UNC\\" + path.substr(2);
  }
  return L"\\\\?\\" + path;
}

bool RecycleWithShell(const std::wstring& path) {
  std::wstring from = path;
  from.push_back(L'\0');
  SHFILEOPSTRUCTW operation = {};
  operation.wFunc = FO_DELETE;
  operation.pFrom = from.c_str();
  operation.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_NOERRORUI | FOF_SILENT;
  const int code = SHFileOperationW(&operation);
  return code == 0 && !operation.fAnyOperationsAborted;
}

bool RecycleWithFileOperation(const std::wstring& path) {
  const HRESULT init = ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool balance = SUCCEEDED(init);
  IFileOperation* operation = nullptr;
  IShellItem* item = nullptr;
  bool ok = false;
  HRESULT hr = ::CoCreateInstance(CLSID_FileOperation, nullptr, CLSCTX_ALL,
                                  IID_PPV_ARGS(&operation));
  if (SUCCEEDED(hr) && operation != nullptr) {
    operation->SetOperationFlags(FOF_ALLOWUNDO | FOF_NOCONFIRMATION |
                                 FOF_SILENT | FOF_NOERRORUI);
    hr = ::SHCreateItemFromParsingName(path.c_str(), nullptr,
                                       IID_PPV_ARGS(&item));
    if (SUCCEEDED(hr) && item != nullptr) {
      hr = operation->DeleteItem(item, nullptr);
      if (SUCCEEDED(hr)) {
        hr = operation->PerformOperations();
      }
      BOOL aborted = FALSE;
      if (SUCCEEDED(hr)) {
        operation->GetAnyOperationsAborted(&aborted);
      }
      ok = SUCCEEDED(hr) && !aborted;
    }
  }
  if (item != nullptr) {
    item->Release();
  }
  if (operation != nullptr) {
    operation->Release();
  }
  if (balance) {
    ::CoUninitialize();
  }
  return ok;
}

std::string RecycleItem(const std::wstring& original) {
  const std::wstring path = NormalizeSlashes(original);
  if (RecycleWithFileOperation(ExtendedPath(path))) {
    return {};
  }
  if (path.size() < MAX_PATH && RecycleWithShell(path)) {
    return {};
  }
  return "Could not move that item to the Recycle Bin.";
}

void RegisterHostChannel(flutter::BinaryMessenger* messenger) {
  static std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      channel;
  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.unfo/host", &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const auto* arguments = call.arguments();
        const auto* path = arguments == nullptr
                               ? nullptr
                               : std::get_if<std::string>(arguments);
        if (path == nullptr || path->empty()) {
          result->Error("bad_args", "Expected a file path.");
          return;
        }
        std::wstring wide = Utf16FromUtf8(*path);
        if (wide.empty()) {
          result->Error("bad_args", "Could not read that path.");
          return;
        }
        if (call.method_name() == "preview") {
          const INT_PTR code = reinterpret_cast<INT_PTR>(::ShellExecuteW(
              nullptr, L"open", NormalizeSlashes(wide).c_str(), nullptr,
              nullptr, SW_SHOWNORMAL));
          if (code <= 32) {
            result->Error("preview_failed", "Could not open that item.");
            return;
          }
          result->Success();
          return;
        }
        if (call.method_name() != "moveToTrash") {
          result->NotImplemented();
          return;
        }
        const std::string error = RecycleItem(wide);
        if (!error.empty()) {
          result->Error("trash_failed", error);
          return;
        }
        result->Success();
      });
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
  RegisterHostChannel(flutter_controller_->engine()->messenger());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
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
