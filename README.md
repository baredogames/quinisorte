# quiniSorte

Simulador de **La Quiniela** con lo más apostado de cada jornada.

- **Jornada**: los 15 partidos con el % apostado a 1, X y 2.
- **Simular**: apuestas sencillas, múltiples y reducidas.
- **En directo**: marcador, goles, tarjetas, estadísticas y chat de cada partido.

Hecho con Flutter + Firebase (Authentication y Realtime Database).
Datos de partidos en directo y "% estimado": [API-Football](https://www.api-football.com/),
a través de GitHub Actions (la app no lleva ninguna clave de API-Football).

> quiniSorte no está relacionado con Loterías y Apuestas del Estado.
> Juega con responsabilidad. Solo para mayores de 18 años.

## Descargas

- **Android**: Google Play, o el APK de la última [Release](https://github.com/baredogames/quinisorte/releases).
- **Web**: <https://baredogames.github.io/quinisorte/> (sin publicidad).

## Compilar el proyecto

Necesitas [Flutter](https://docs.flutter.dev/get-started/install) (canal estable).

### 1. Archivos que NO están en el repositorio

Por seguridad, estos archivos no se suben a GitHub (ver `.gitignore`). Tienes que crearlos tú:

| Archivo | Cómo conseguirlo |
|---|---|
| `lib/firebase_options.dart` y `android/app/google-services.json` | `flutterfire configure --project=<tu-proyecto>` |
| `claves.json` | Solo para probar los scripts de `.github/scripts` en tu ordenador: copia `claves.example.json` |
| `android/key.properties` y el keystore `.jks` | Solo para firmar la versión de Play Store ([guía](https://docs.flutter.dev/deployment/android#sign-the-app)) |

### 2. Firebase

1. En la consola de Firebase activa **Authentication → Correo electrónico/contraseña**.
2. Crea una **Realtime Database** (región `europe-west1`) y pega en **Reglas** el
   contenido de `firebase/database.rules.json`.
3. El administrador (el único que puede publicar la jornada) se define en
   `lib/admin.dart` (`correoAdmin`) y en las reglas.

### 3. Compilar

```bash
flutter pub get
flutter test

# Android (Play Store y APK)
flutter build appbundle --release
flutter build apk --release

# Web
flutter build web --release --base-href /quinisorte/
```

## Datos automáticos (GitHub Actions)

La app solo lee Firebase. Los datos los escriben estos workflows (pestaña **Actions**):

| Workflow | Qué hace |
|---|---|
| **Actualizar jornada** | Enlaza cada partido de `jornada/actual` con su partido de API-Football y calcula el "% estimado" con las cuotas 1X2. No toca los partidos marcados como "manual" ni los que tienen "% LAE". |
| **Directo** | Durante los partidos de la jornada, copia marcador, incidencias y estadísticas a `directo/{id}` (1 petición por minuto; nada si no hay partidos). |
| **Publicar jornada** | Publica una jornada completa desde un JSON (validándola antes). |
| **Probar fuentes de la jornada** | Comprueba qué webs publican la jornada (solo lectura). |

Secrets necesarios (**Settings → Secrets and variables → Actions**): `APIFOOTBALL_KEY` y
`FIREBASE_SERVICE_ACCOUNT` (JSON de una cuenta de servicio con el rol
"Firebase Realtime Database Admin"). Las equivalencias de nombres de equipos están en
`datos/equipos.json`.

## Licencia

[GNU General Public License v3.0](LICENSE). Puedes usar, estudiar, modificar y
redistribuir este código, pero las versiones modificadas que distribuyas también
tienen que publicarse con licencia GPL-3.0.
