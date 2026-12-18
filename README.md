# quiniSorte

Simulador de **La Quiniela** con lo más apostado de cada jornada.

- **Jornada**: los 15 partidos con el % apostado a 1, X y 2.
- **Simular**: apuestas sencillas, múltiples y reducidas.
- **En directo**: marcador, goles, tarjetas, estadísticas y chat de cada partido.

Hecho con Flutter + Firebase (Authentication y Realtime Database).
Datos de partidos en directo: [API-Football](https://www.api-football.com/).

> quiniSorte no está relacionado con Loterías y Apuestas del Estado.
> Juega con responsabilidad. Solo para mayores de 18 años.

## Descargas

- **Android**: Google Play, o el APK de la última [Release](https://github.com/baredogames/quinisorte/releases).
- **Web**: <https://baredogames.github.io/quinisorte/> (sin publicidad; la pestaña
  "En directo" no funciona en la web porque no lleva la clave de API-Football).

## Compilar el proyecto

Necesitas [Flutter](https://docs.flutter.dev/get-started/install) (canal estable).

### 1. Archivos que NO están en el repositorio

Por seguridad, estos archivos no se suben a GitHub (ver `.gitignore`). Tienes que crearlos tú:

| Archivo | Cómo conseguirlo |
|---|---|
| `lib/firebase_options.dart` y `android/app/google-services.json` | `flutterfire configure --project=<tu-proyecto>` |
| `claves.json` | Copia `claves.example.json` y pon tu clave de API-Football |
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
flutter build appbundle --release --dart-define-from-file=claves.json
flutter build apk --release --dart-define-from-file=claves.json

# Web (sin clave: todo lo que va en una web es público)
flutter build web --release --base-href /quinisorte/
```

## Licencia

[GNU General Public License v3.0](LICENSE). Puedes usar, estudiar, modificar y
redistribuir este código, pero las versiones modificadas que distribuyas también
tienen que publicarse con licencia GPL-3.0.
