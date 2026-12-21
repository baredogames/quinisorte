# Reglas de R8 para quiniSorte (release con isMinifyEnabled = true).
#
# Flutter, Firebase (Core, Auth, Realtime Database) y Google Mobile Ads traen
# sus propias reglas dentro de cada librería (consumer rules), y el plugin de
# Flutter añade las del motor. Aquí solo va lo que falta. No se usan "-keep"
# generales de Firebase o AdMob: impedirían ofuscar el código y Play Console
# seguiría avisando de "ofuscación DEX" baja.
# Firestore no se usa en esta app.

# --- Flutter ---------------------------------------------------------------
# El motor hace referencia a Play Core (componentes diferidos), que la app no
# usa: sin esto R8 falla con "Missing class com.google.android.play.core...".
-dontwarn com.google.android.play.core.**
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }

# --- Firebase (Auth, Realtime Database) ------------------------------------
# La app lee y escribe mapas, no clases propias, así que no hay modelos que
# conservar. Atributos que Firebase necesita para la reflexión de genéricos.
-keepattributes Signature,*Annotation*,EnclosingMethod,InnerClasses
-dontwarn com.google.firebase.**

# --- Google Mobile Ads (AdMob) ---------------------------------------------
-dontwarn com.google.android.gms.**

# --- Informes de fallos ------------------------------------------------------
# Números de línea en los informes de Play Console (se descifran con el
# mapping.txt que va dentro del AAB).
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
