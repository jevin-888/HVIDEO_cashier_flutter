#include "flutter_window.h"

#include <optional>
#include <exception>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "discovery_interfaces.h"

namespace {
constexpr UINT kCloseApplication = WM_APP + 1;
}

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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "hvideo_cashier/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "version") {
          result->Success(flutter::EncodableValue(FLUTTER_VERSION));
          return;
        }
        if (call.method_name() == "stopServiceCallSpeech") {
          service_call_speech_.Stop();
          result->Success();
          return;
        }
        if (call.method_name() == "playServiceCallAudio") {
          const auto* wave = call.arguments()
              ? std::get_if<std::vector<uint8_t>>(call.arguments()) : nullptr;
          const HRESULT hr = wave ? service_call_speech_.PlayWave(*wave)
                                  : E_INVALIDARG;
          if (FAILED(hr)) {
            result->Error("speech_audio_failed", "Offline audio playback failed",
                          flutter::EncodableValue(static_cast<int64_t>(hr)));
          } else {
            result->Success();
          }
          return;
        }
        if (call.method_name() == "speakServiceCall") {
          const auto* args = call.arguments()
              ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
          const std::string* text = nullptr;
          const std::string* language = nullptr;
          if (args) {
            const auto t = args->find(flutter::EncodableValue("text"));
            const auto l = args->find(flutter::EncodableValue("language"));
            if (t != args->end()) text = std::get_if<std::string>(&t->second);
            if (l != args->end()) language = std::get_if<std::string>(&l->second);
          }
          if (!text || !language) {
            result->Error("speech_arguments", "Missing speech text or language");
            return;
          }
          const HRESULT hr = service_call_speech_.Speak(*text, *language);
          if (FAILED(hr)) {
            result->Error("speech_unavailable", "Windows speech unavailable",
                          flutter::EncodableValue(static_cast<int64_t>(hr)));
          } else {
            result->Success();
          }
          return;
        }
        if (call.method_name() == "discoveryInterfaces") {
          try {
            result->Success(flutter::EncodableValue(GetDiscoveryInterfaces()));
          } catch (const std::exception& error) {
            result->Error("network_interfaces_failed", error.what());
          }
          return;
        }
        if (call.method_name() != "close") {
          result->NotImplemented();
          return;
        }
        // Close on the next native message, after this channel reply completes.
        // A thread-only WM_QUIT from Flutter can be consumed by a nested loop.
        if (!PostMessage(GetHandle(), kCloseApplication, 0, 0)) {
          result->Error("close_failed", "Unable to close the cashier window");
          return;
        }
        result->Success();
      });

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
  service_call_speech_.Stop();
  if (window_channel_) {
    window_channel_->SetMethodCallHandler(nullptr);
    window_channel_.reset();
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
  if (message == kCloseApplication) {
    // Destroy the actual top-level window; WM_DESTROY then exits the runner.
    DestroyWindow(hwnd);
    return 0;
  }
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
