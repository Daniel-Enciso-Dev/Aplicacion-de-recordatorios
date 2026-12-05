#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <shellapi.h>

#include <memory>

#include "win32_window.h"

// Lo manda una segunda copia de la app para que esta se muestre.
constexpr UINT kShowAppMessage = WM_APP + 2;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Ícono en la bandeja del sistema: al cerrar la ventana la app sigue
  // corriendo ahí para sincronizar; "Salir" la cierra de verdad.
  void AddTrayIcon();
  void RemoveTrayIcon();
  void ShowFromTray();
  void ShowTrayMenu();

  // Widget de escritorio: la misma ventana, pequeña, sin marco, fuera de la
  // barra de tareas y pegada a la esquina superior derecha. Dart la controla
  // por el canal "recordatorios/ventana".
  void SetupChannel();
  void EnterWidgetMode();
  void LeaveWidgetMode();
  void ApplyTopmost();
  void NotifyMode();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool widget_mode_ = false;
  bool widget_on_top_ = false;
  LONG_PTR normal_style_ = 0;
  LONG_PTR normal_ex_style_ = 0;
  WINDOWPLACEMENT normal_placement_ = {};

  NOTIFYICONDATAW tray_icon_ = {};
  bool tray_added_ = false;
  bool quitting_ = false;
  UINT taskbar_created_message_ = 0;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
