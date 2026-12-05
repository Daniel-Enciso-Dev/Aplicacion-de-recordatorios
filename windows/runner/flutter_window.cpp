#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cwchar>
#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kMenuOpen = 1;
constexpr UINT kMenuQuit = 2;
constexpr UINT kMenuWidget = 3;

// Tamaño del widget (en píxeles lógicos) y separación del borde.
constexpr int kWidgetWidth = 360;
constexpr int kWidgetHeight = 520;
constexpr int kWidgetMargin = 12;

// Esquinas redondeadas en Windows 11 (en Windows 10 se ignora).
constexpr DWORD kDwmCornerPreference = 33;  // DWMWA_WINDOW_CORNER_PREFERENCE
constexpr DWORD kDwmCornerRound = 2;        // DWMWCP_ROUND
constexpr DWORD kDwmCornerDefault = 0;      // DWMWCP_DEFAULT

bool HasArgument(const wchar_t* arg) {
  return wcsstr(::GetCommandLineW(), arg) != nullptr;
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
  SetupChannel();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (HasArgument(L"--widget")) {
      // Al iniciar con Windows con el widget activado: solo la ventanita.
      EnterWidgetMode();
    } else if (!HasArgument(L"--minimized")) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  taskbar_created_message_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  AddTrayIcon();
  return true;
}

void FlutterWindow::SetupChannel() {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "recordatorios/ventana",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& name = call.method_name();
        if (name == "widget") {
          EnterWidgetMode();
          result->Success();
        } else if (name == "normal") {
          LeaveWidgetMode();
          result->Success();
        } else if (name == "encima") {
          const auto* value = std::get_if<bool>(call.arguments());
          widget_on_top_ = value != nullptr && *value;
          ApplyTopmost();
          result->Success();
        } else if (name == "ocultar") {
          ::ShowWindow(GetHandle(), SW_HIDE);
          result->Success();
        } else if (name == "arrastrar") {
          result->Success();
          // Mover la ventana sin marco como si se arrastrara su barra de título.
          ::ReleaseCapture();
          ::SendMessageW(GetHandle(), WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::NotifyMode() {
  if (channel_) {
    channel_->InvokeMethod("modo", std::make_unique<flutter::EncodableValue>(
                                       widget_mode_ ? "widget" : "normal"));
  }
}

void FlutterWindow::EnterWidgetMode() {
  HWND hwnd = GetHandle();
  if (!widget_mode_) {
    normal_placement_.length = sizeof(normal_placement_);
    ::GetWindowPlacement(hwnd, &normal_placement_);
    normal_style_ = ::GetWindowLongPtrW(hwnd, GWL_STYLE);
    normal_ex_style_ = ::GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    widget_mode_ = true;
    NotifyMode();
  }

  // Se oculta mientras cambia el estilo para que la barra de tareas lo note.
  ::ShowWindow(hwnd, SW_HIDE);
  ::SetWindowLongPtrW(hwnd, GWL_STYLE,
                      (normal_style_ & ~(WS_OVERLAPPEDWINDOW | WS_MAXIMIZE |
                                         WS_MINIMIZE | WS_VISIBLE)) |
                          WS_POPUP);
  ::SetWindowLongPtrW(hwnd, GWL_EXSTYLE,
                      (normal_ex_style_ & ~WS_EX_APPWINDOW) | WS_EX_TOOLWINDOW);
  ::DwmSetWindowAttribute(hwnd, kDwmCornerPreference, &kDwmCornerRound,
                          sizeof(kDwmCornerRound));

  // Esquina superior derecha del área de trabajo (sin la barra de tareas)
  // del monitor donde está la ventana.
  HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  ::GetMonitorInfoW(monitor, &info);
  const RECT& work = info.rcWork;
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const int margin = ::MulDiv(kWidgetMargin, dpi, 96);
  const int width = (std::min)(static_cast<int>(::MulDiv(kWidgetWidth, dpi, 96)),
                               static_cast<int>(work.right - work.left - 2 * margin));
  const int height =
      (std::min)(static_cast<int>(::MulDiv(kWidgetHeight, dpi, 96)),
                 static_cast<int>(work.bottom - work.top - 2 * margin));
  ::SetWindowPos(hwnd, widget_on_top_ ? HWND_TOPMOST : HWND_NOTOPMOST,
                 work.right - width - margin, work.top + margin, width, height,
                 SWP_FRAMECHANGED | SWP_NOACTIVATE);
  // Sin robar el foco: al iniciar sesión no debe interrumpir lo que se abre.
  ::ShowWindow(hwnd, SW_SHOWNOACTIVATE);
}

void FlutterWindow::LeaveWidgetMode() {
  HWND hwnd = GetHandle();
  if (!widget_mode_) {
    ShowFromTray();
    return;
  }
  widget_mode_ = false;
  NotifyMode();

  ::ShowWindow(hwnd, SW_HIDE);
  ::SetWindowLongPtrW(hwnd, GWL_STYLE, normal_style_ & ~(WS_VISIBLE | WS_MAXIMIZE | WS_MINIMIZE));
  ::SetWindowLongPtrW(hwnd, GWL_EXSTYLE, normal_ex_style_);
  ::DwmSetWindowAttribute(hwnd, kDwmCornerPreference, &kDwmCornerDefault,
                          sizeof(kDwmCornerDefault));
  ::SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  // Vuelve al tamaño y lugar que tenía la ventana normal.
  WINDOWPLACEMENT placement = normal_placement_;
  placement.showCmd =
      placement.showCmd == SW_SHOWMAXIMIZED ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  ::SetWindowPlacement(hwnd, &placement);
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::ApplyTopmost() {
  ::SetWindowPos(GetHandle(),
                 widget_mode_ && widget_on_top_ ? HWND_TOPMOST : HWND_NOTOPMOST,
                 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

void FlutterWindow::AddTrayIcon() {
  tray_icon_ = {};
  tray_icon_.cbSize = sizeof(tray_icon_);
  tray_icon_.hWnd = GetHandle();
  tray_icon_.uID = 1;
  tray_icon_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_icon_.uCallbackMessage = kTrayMessage;
  tray_icon_.hIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON), 0));
  wcscpy_s(tray_icon_.szTip, L"Recordatorios");
  tray_added_ = ::Shell_NotifyIconW(NIM_ADD, &tray_icon_) == TRUE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (tray_added_) {
    ::Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
    tray_added_ = false;
  }
}

void FlutterWindow::ShowFromTray() {
  HWND hwnd = GetHandle();
  if (widget_mode_) {
    // "Abrir" desde el widget o la bandeja vuelve a la ventana completa.
    LeaveWidgetMode();
    return;
  }
  ::ShowWindow(hwnd, SW_SHOW);
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayMenu() {
  HWND hwnd = GetHandle();
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Abrir Recordatorios");
  ::AppendMenuW(menu, MF_STRING, kMenuWidget, L"Mostrar widget");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"Salir");
  POINT cursor;
  ::GetCursorPos(&cursor);
  // Necesario para que el menú se cierre al hacer clic fuera.
  ::SetForegroundWindow(hwnd);
  UINT command = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                  cursor.x, cursor.y, 0, hwnd, nullptr);
  ::DestroyMenu(menu);
  if (command == kMenuOpen) {
    ShowFromTray();
  } else if (command == kMenuWidget) {
    EnterWidgetMode();
  } else if (command == kMenuQuit) {
    quitting_ = true;
    ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
  }
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Bandeja del sistema: cerrar la ventana solo la oculta.
  if (message == WM_CLOSE && !quitting_ && tray_added_) {
    ::ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (message == kTrayMessage) {
    switch (LOWORD(lparam)) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        ShowFromTray();
        break;
      case WM_RBUTTONUP:
      case WM_CONTEXTMENU:
        ShowTrayMenu();
        break;
    }
    return 0;
  }
  if (message == kShowAppMessage) {
    ShowFromTray();
    return 0;
  }
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    // El Explorador se reinició: hay que volver a poner el ícono.
    tray_added_ = false;
    AddTrayIcon();
    return 0;
  }
  if (message == WM_ENDSESSION && wparam) {
    quitting_ = true;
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
