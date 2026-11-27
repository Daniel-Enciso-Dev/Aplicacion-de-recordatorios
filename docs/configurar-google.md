# Configurar Google (una sola vez)

La app necesita un proyecto en Google Cloud para iniciar sesión y guardar en tu Drive. Son unos 15 minutos. Todo es gratis.

## 1. Proyecto y API

1. Entra a <https://console.cloud.google.com/> con tu cuenta de Google.
2. Arriba, en el selector de proyectos, elige **Proyecto nuevo**. Nombre: `Recordatorios`. Crear.
3. Menú ☰ → **APIs y servicios** → **Biblioteca**. Busca **Google Drive API** y pulsa **Habilitar**.
   (Para la etapa 4 habilitarás también **Google Calendar API**.)

## 2. Pantalla de consentimiento

1. **APIs y servicios** → **Pantalla de consentimiento de OAuth** (o **Google Auth Platform** → **Información de la marca**).
2. Tipo de usuario: **Externo**. Nombre de la app: `Recordatorios`. Correo de asistencia y de contacto: el tuyo.
3. En **Acceso a los datos** (o **Permisos**), agrega el permiso `https://www.googleapis.com/auth/drive.appdata`.
4. En **Público**, pulsa **Publicar app** para pasarla a **En producción**. Si se queda en "Prueba", Google cierra la sesión cada 7 días.

## 3. Credenciales (tres clientes OAuth)

En **APIs y servicios** → **Credenciales** → **Crear credenciales** → **ID de cliente de OAuth**, crea estos tres:

| Tipo de aplicación | Datos que pide | Qué guardar |
| --- | --- | --- |
| **Aplicación web** | Nombre: `Recordatorios web`. Sin URIs. | El **ID de cliente** |
| **Android** | Nombre del paquete: `com.danielenciso.recordatorios`. Huella SHA-1: la de la llave de firma (abajo). | Nada |
| **App de escritorio** | Nombre: `Recordatorios Windows` | El **ID de cliente** y el **Secreto del cliente** |

## 4. Secretos en GitHub

En el repositorio: **Settings** → **Secrets and variables** → **Actions** → **New repository secret**:

| Nombre | Valor |
| --- | --- |
| `GOOGLE_WEB_CLIENT_ID` | ID del cliente web |
| `GOOGLE_DESKTOP_CLIENT_ID` | ID del cliente de escritorio |
| `GOOGLE_DESKTOP_CLIENT_SECRET` | Secreto del cliente de escritorio |
| `ANDROID_KEYSTORE_BASE64` | La llave de firma del APK en base64 |
| `ANDROID_KEYSTORE_PASSWORD` | La contraseña de esa llave |

### La llave de firma del APK

Google reconoce la app de Android por la huella SHA-1 de la llave con que se firma, así que todas las compilaciones deben usar la misma llave. Para crearla (en una PC con Java):

```bash
keytool -genkeypair -keystore recordatorios.jks -alias recordatorios -keyalg RSA -keysize 2048 -validity 10000
keytool -list -v -keystore recordatorios.jks -alias recordatorios   # muestra la SHA-1
```

Pega la SHA-1 en el cliente Android, y sube el archivo como secreto en base64 (`base64 -w0 recordatorios.jks` en Linux, o `[Convert]::ToBase64String([IO.File]::ReadAllBytes("recordatorios.jks"))` en PowerShell).

Guarda `recordatorios.jks` y su contraseña en un lugar seguro. Si se pierde, se crea otra llave y se cambia la SHA-1 en Google Cloud; pero el teléfono tendrá que desinstalar la app antes de instalar una firmada con la llave nueva.

## 5. Compilar

Con los secretos puestos, cada compilación de **Compilar** en GitHub Actions ya trae Google configurado. En la app: **Ajustes** → **Iniciar sesión**.
