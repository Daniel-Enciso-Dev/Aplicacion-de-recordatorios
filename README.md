# Recordatorios

App de recordatorios para **Android** y **Windows**, hecha con Flutter. Los datos se guardan en el dispositivo y, en las siguientes etapas, se sincronizarán con Google Drive y se copiarán a Google Calendar.

Diseño completo: [documento de diseño](https://claude.ai/artifact/DLPCuPNteboFeTBBPdXj5B).

## Estado: etapa 1 (app local)

| Etapa | Qué incluye | Estado |
| --- | --- | --- |
| 1. App local | Recordatorios, listas, repeticiones, avisos con Completar y Posponer | Hecha |
| 2. Inicio de sesión y Drive | OAuth en Android y Windows, subir y bajar el archivo de cada dispositivo | Pendiente |
| 3. Sincronización completa | Fusión entre dispositivos, segundo plano, reprogramar avisos | Pendiente |
| 4. Google Calendar | Calendario "Recordatorios" con un evento por recordatorio | Pendiente |

### Qué hace hoy

- **Hoy:** recordatorios vencidos, de hoy y de mañana; se completan con un toque.
- **Listas:** Todos, Sin lista y tus listas con color; búsqueda y "Mostrar completados". En Windows, listas y recordatorios lado a lado.
- **Crear / editar:** título, notas, fecha y hora, repetición (diaria, semanal con días, mensual, anual), lista y prioridad alta.
- **Avisos:** notificaciones programadas en el sistema, con botones **Completar** y **Posponer**. Completar un recordatorio que se repite lo mueve a su próxima fecha.
- **Ajustes:** tiempo de posponer, permisos de Android, tema claro u oscuro, copia de seguridad en JSON por portapapeles.

## Descargar la app

Cada cambio compila la app en GitHub Actions (pestaña **Actions** → la última ejecución de **Compilar** → sección **Artifacts**):

- `recordatorios-android`: el archivo `app-release.apk`. Cópialo al teléfono e instálalo (Android pedirá permitir apps de origen desconocido).
- `recordatorios-windows`: la carpeta de la app. Descomprímela y abre `recordatorios.exe`.

La APK está firmada con la llave de depuración: sirve para instalarla tú, no para publicarla en Google Play.

## Desarrollo

Requisitos: Flutter 3.50 o superior.

```bash
flutter pub get
flutter run -d windows        # o con un teléfono Android conectado
flutter test                  # pruebas
dart run build_runner build   # si cambias lib/data/database.dart
```

### Estructura

```
lib/
  main.dart                     arranque de la app
  app_controller.dart           estado global: ajustes y acciones desde avisos
  data/database.dart            tablas (drift + SQLite)
  data/repository.dart          lectura y escritura; marca quién y cuándo cambió
  logic/recurrence.dart         cálculo de repeticiones
  logic/schedule.dart           qué avisos programar
  services/notification_service.dart   avisos de Android y Windows
  ui/                           pantallas
test/                           pruebas
```

Cada recordatorio guarda `updatedAt`, `updatedBy` (id del dispositivo) y una marca `deleted` en lugar de borrarse: es lo que necesitará la sincronización con Drive para decidir qué versión gana.
