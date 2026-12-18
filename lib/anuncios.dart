import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:flutter/foundation.dart';


/// Publicidad con AdMob, preparada pero APAGADA.
///
/// Para activarla en el futuro:
///  1. Crea la app en admob.google.com y un bloque de anuncios "Banner".
///  2. Cambia [activos] a true y pon tu id de bloque en [bannerId].
///  3. Cambia el APPLICATION_ID de AndroidManifest.xml por el tuyo.
///  4. En Play Console → Contenido de la aplicación → Anuncios: marca "Sí".
class Anuncios {
  /// AdMob no existe en la versión web: allí los anuncios siempre están apagados.
  static const bool activos = !kIsWeb;

  // Id de PRUEBA de Google. Sustitúyelo por el tuyo (ca-app-pub-XXXX/YYYY).
    static const String bannerId = kReleaseMode
      ? 'ca-app-pub-6723762664818501/3943406907'
      : 'ca-app-pub-3940256099942544/6300978111';


  static bool _listo = false;

  /// Pide el consentimiento (obligatorio en la UE) y arranca AdMob.
  static Future<void> iniciar() async {
    if (!activos || _listo) return;
    final params = ConsentRequestParameters();
    ConsentInformation.instance.requestConsentInfoUpdate(params, () async {
      if (await ConsentInformation.instance.isConsentFormAvailable()) {
        ConsentForm.loadAndShowConsentFormIfRequired((_) {});
      }
    }, (_) {});
    await MobileAds.instance.initialize();
    _listo = true;
  }
}

/// Banner que no ocupa nada mientras la publicidad esté apagada.
class BannerAnuncio extends StatefulWidget {
  const BannerAnuncio({super.key});
  @override
  State<BannerAnuncio> createState() => _BannerAnuncioState();
}

class _BannerAnuncioState extends State<BannerAnuncio> {
  BannerAd? banner;
  bool cargado = false;

  @override
  void initState() {
    super.initState();
    if (!Anuncios.activos) return;
    banner = BannerAd(
      adUnitId: Anuncios.bannerId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) => setState(() => cargado = true),
        onAdFailedToLoad: (ad, _) => ad.dispose(),
      ),
    )..load();
  }

  @override
  void dispose() {
    banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!Anuncios.activos || !cargado || banner == null) return const SizedBox.shrink();
    return SizedBox(
      width: banner!.size.width.toDouble(),
      height: banner!.size.height.toDouble(),
      child: AdWidget(ad: banner!),
    );
  }
}
