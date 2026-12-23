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
| **Directo** | Durante los partidos de la jornada, copia marcador, incidencias y estadísticas a `directo/{id}` (1 petición por minuto; nada si no hay partidos). Al empezar rellena los resultados finales que falten. |
| **Jornada automática** | Lee la próxima jornada de quiniela15.com (respetando su robots.txt), la valida (15 partidos, equipos de `datos/equipos.json`, partidos reales de API-Football, sin repetidos, fechas futuras) y la publica si la actual ya ha terminado; después lanza "Actualizar jornada". Si algo no cuadra, no publica y termina en error. |
| **Publicar jornada** | Publica una jornada completa desde un JSON (validándola antes). |
| **Probar fuentes de la jornada** | Comprueba qué webs publican la jornada (solo lectura). |

Secrets necesarios (**Settings → Secrets and variables → Actions**): `APIFOOTBALL_KEY` y
`FIREBASE_SERVICE_ACCOUNT` (JSON de una cuenta de servicio con el rol
"Firebase Realtime Database Admin"). Las equivalencias de nombres de equipos están en
`datos/equipos.json`.

### Lanzar "Directo" a su hora (cron-job.org)

El cron de GitHub puede retrasarse horas (entre 2 y 5 horas el 19 y 20/12/2026), así que
"Directo" no tiene cron propio: lo lanza [cron-job.org](https://cron-job.org) (gratis)
mediante la API de GitHub. También se puede lanzar a mano desde **Actions**.

1. **Token de GitHub** (solo para esto): GitHub → Settings → Developer settings →
   Personal access tokens → **Fine-grained tokens** → Generate new token.
   - Resource owner: `baredogames`. Repository access: **Only select repositories** → `quinisorte`.
   - Permissions → Repository permissions → **Actions: Read and write** (nada más).
   - Caducidad: la más larga que permita; apunta la fecha para renovarlo.
2. **cron-job.org** → Create cronjob:
   - URL: `https://api.github.com/repos/baredogames/quinisorte/actions/workflows/directo.yml/dispatches`
   - Horario (crontab, zona horaria **Europe/Madrid**, cambia sola con el horario de verano):
     `20 11-23 * * *` → cada hora a las :20, de 11:20 a 23:20, todos los días (así
     se siguen también las jornadas en viernes o entre semana). Los días sin partidos
     cada ejecución termina en 1 minuto sin gastar peticiones de API-Football.
   - Activa el aviso por correo de cron-job.org cuando una ejecución falle y apunta
     cuándo caduca el token.
   - Advanced → Request method **POST**; headers:
     `Accept: application/vnd.github+json`, `Authorization: Bearer <token>`,
     `X-GitHub-Api-Version: 2022-11-28`, `Content-Type: application/json`;
     body: `{"ref":"main","inputs":{"simular":"false","minutos":"62"}}`
   - "Test run": debe responder **204** y aparecer una ejecución "Directo" en Actions.

## Licencia

[GNU General Public License v3.0](LICENSE). Puedes usar, estudiar, modificar y
redistribuir este código, pero las versiones modificadas que distribuyas también
tienen que publicarse con licencia GPL-3.0.
