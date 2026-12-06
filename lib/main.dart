import 'app_update_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'splash_remote_config.dart';
import 'quick_donation_widget.dart';
import 'charity_about_content.dart';
import 'charity_voice_assistant.dart';
import 'charity_account_page.dart';
import 'package:audioplayers/audioplayers.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:google_fonts/google_fonts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Render the school welcome image immediately instead of holding the
  // Android system splash while Firebase and notification channels initialize.
  runApp(const AltaawunApp());
  unawaited(_initializeStartupServices());
}

Future<void> _initializeStartupServices() async {
  // Optional notification services must never block the first Flutter frame.
  try {
    await Firebase.initializeApp();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _registerEarlyIosTaps();
    }
  } catch (error) {
    debugPrint('Firebase unavailable at startup: $error');
  }
  try {
    await _initializeNotificationChannels();
  } catch (error) {
    debugPrint('Notification channels unavailable at startup: $error');
  }
}

final ValueNotifier<RemoteMessage?> _pendingIosTap = ValueNotifier<RemoteMessage?>(null);
bool _iosTapListenerReady = false;
bool _iosInitialLookupDone = false;
Future<void> _registerEarlyIosTaps() async {
  if (!_iosTapListenerReady) {
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _pendingIosTap.value = message;
    });
    _iosTapListenerReady = true;
  }
  if (!_iosInitialLookupDone) {
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    _iosInitialLookupDone = true;
    if (initial != null && _pendingIosTap.value == null) {
      _pendingIosTap.value = initial;
    }
  }
}

String get _notificationChannelPrefix => Platform.isAndroid ? 'altaawun_tone_v3_' : 'altaawun_tone_v2_';
final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
final ValueNotifier<String?> notificationTapUrl = ValueNotifier<String?>(null);

Future<void> _initializeNotificationChannels() async {
  // These channels and the icon resource are Android-only.
  if (defaultTargetPlatform != TargetPlatform.android) return;
  await _localNotifications.initialize(const InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  ), onDidReceiveNotificationResponse: (response) {
    notificationTapUrl.value = response.payload;
  });
  final launch = await _localNotifications.getNotificationAppLaunchDetails();
  if (launch?.didNotificationLaunchApp == true) {
    notificationTapUrl.value = launch?.notificationResponse?.payload;
  }
  final android = _localNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  for (final tone in const ['urgent', 'news', 'soft', 'default', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15']) {
    for (final vibration in [true, false]) {
      final isDefault = tone == 'default';
      await android?.createNotificationChannel(AndroidNotificationChannel(
        _notificationChannelPrefix + tone + (vibration ? '_vibrate' : '_silent'),
        'إشعارات الجمعية - ' + tone + (vibration ? ' مع اهتزاز' : ' بدون اهتزاز'),
        description: 'قناة صوت إشعارات الجمعية',
        importance: Importance.high,
        playSound: true,
        sound: isDefault ? null : RawResourceAndroidNotificationSound('altaawun_' + tone),
        enableVibration: vibration,
      ));
    }
  }
}

const green = Color(0xFF00642D);
const deepGreen = Color(0xFF004521);
const red = Color(0xFFB70922);
const ivory = Color(0xFFF8F8F5);

final ValueNotifier<String> selectedAppFont = ValueNotifier('Cairo');
final ValueNotifier<String> selectedAppFontSize = ValueNotifier('medium');

class AltaawunApp extends StatefulWidget {
  const AltaawunApp({super.key});
  @override
  State<AltaawunApp> createState() => _AltaawunAppState();
}

class _AltaawunAppState extends State<AltaawunApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  bool _checkingUpdate = false;

  Future<void> _checkUpdate({bool manual = false}) async {
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null || _checkingUpdate) return;
    _checkingUpdate = true;
    try {
      await AppUpdateService.checkForUpdates(context, manual: manual);
    } finally {
      _checkingUpdate = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
    _restoreTypography();
  }

  Future<void> _restoreTypography() async {
    final prefs = await SharedPreferences.getInstance();
    // One-time migration: earlier builds saved Tajawal as the default.
    // Apply the new Cairo design once, then respect subsequent user choices.
    if (!(prefs.getBool('cairo_default_migrated') ?? false)) {
      final previous = prefs.getString('app_font');
      if (previous == null || previous == 'Tajawal') {
        await prefs.setString('app_font', 'Cairo');
      }
      await prefs.setBool('cairo_default_migrated', true);
    }
    selectedAppFont.value = prefs.getString('app_font') ?? 'Cairo';
    selectedAppFontSize.value = prefs.getString('app_font_size') ?? 'medium';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: selectedAppFont,
    builder: (context, font, _) => ValueListenableBuilder<String>(
      valueListenable: selectedAppFontSize,
      builder: (context, size, _) {
        final textTheme = switch (font) {
          'Cairo' => GoogleFonts.cairoTextTheme(),
          'Almarai' => GoogleFonts.almaraiTextTheme(),
          'Amiri' => GoogleFonts.amiriTextTheme(),
          _ => GoogleFonts.tajawalTextTheme(),
        };
        final scale = size == 'small' ? 0.9 : size == 'large' ? 1.15 : 1.0;
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'جمعية التعاون الخيرية',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            textTheme: textTheme.copyWith(
              headlineLarge: textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800),
              headlineMedium: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
              headlineSmall: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              titleLarge: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              titleMedium: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            scaffoldBackgroundColor: Colors.white,
            canvasColor: Colors.white,
            dialogBackgroundColor: Colors.white,
            colorScheme: ColorScheme.fromSeed(seedColor: green).copyWith(
              surface: Colors.white,
              onSurface: Colors.black87,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
            appBarTheme: const AppBarTheme(backgroundColor: green, foregroundColor: Colors.white, centerTitle: true),
          ),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox(),
            ),
          ),
          home: const SplashScreen(),
        );
      },
    ),
  );
}

class ProductDetailScreen extends StatelessWidget {
  final Map<String, dynamic> product;
  const ProductDetailScreen({super.key, required this.product});

  @override
  Widget build(BuildContext context) {
    final name = (product['name'] ?? 'تفاصيل المنتج').toString();
    final image = (product['image'] ?? '').toString();
    final price = (product['price'] ?? '').toString();
    final description = (product['description'] ?? '').toString();
    final link = (product['link'] ?? '').toString();
    final uri = Uri.tryParse(link);
    final validLink = uri != null && uri.scheme == 'https' &&
        (uri.host == 'aytamaliraq.com' || uri.host == 'www.aytamaliraq.com');
    return Scaffold(
      appBar: AppBar(title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (image.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(image, height: 260, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox(
                height: 180, child: Icon(Icons.shopping_bag, size: 80))),
          ),
        const SizedBox(height: 18),
        Text(name, style: Theme.of(context).textTheme.headlineSmall),
        if (price.isNotEmpty && defaultTargetPlatform != TargetPlatform.iOS) ...[
          const SizedBox(height: 10),
          Text(price, style: const TextStyle(
            color: green, fontSize: 20, fontWeight: FontWeight.bold)),
        ],
        if (description.isNotEmpty) ...[
          const SizedBox(height: 18),
          _DetailText(description),
        ],
        const SizedBox(height: 26),
        // Apple review: hide unfinished donation/payment actions on iOS.
        // Android retains the existing purchase flow unchanged.
        if (defaultTargetPlatform != TargetPlatform.iOS) ...[
          FilledButton.icon(
            onPressed: validLink ? () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => DonationWebScreen(url: link))) : null,
            icon: const Icon(Icons.volunteer_activism),
            label: const Text('تبرع الآن'),
          ),
          const SizedBox(height: 8),
          const Text('يتم إكمال التبرع عبر صفحة المنتج الآمنة على موقع الجمعية داخل التطبيق.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
        ] else
          const Text('للاطلاع على تفاصيل برامج الجمعية. التبرع الإلكتروني غير متاح حاليًا في نسخة iPhone.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
      ]),
    );
  }
}

class DonationWebScreen extends StatefulWidget {
  final String url;
  const DonationWebScreen({super.key, required this.url});
  @override
  State<DonationWebScreen> createState() => _DonationWebScreenState();
}

class _DonationWebScreenState extends State<DonationWebScreen> {
  late final WebViewController controller;
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null || !['https', 'http'].contains(uri.scheme)) return NavigationDecision.prevent;
          return NavigationDecision.navigate;
        },
      ))
      ;
    controller.loadRequest(Uri.parse(widget.url));
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إكمال التبرع')),
    body: WebViewWidget(controller: controller),
  );
}


String _asciiPhone(String value) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  return value.replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) {
    final ch = m.group(0)!;
    final index = arabic.indexOf(ch);
    return (index >= 0 ? index : persian.indexOf(ch)).toString();
  });
}

final _detailPhonePattern = RegExp(r'(?<![0-9٠-٩۰-۹+])(?:\+[0-9٠-٩۰-۹]{8,15}|0[٧7۷][0-9٠-٩۰-۹]{9}|[2-9٢-٩۲-۹][0-9٠-٩۰-۹]{9})(?![0-9٠-٩۰-۹])');

String? _internationalPhone(String raw) {
  final value = _asciiPhone(raw).replaceAll(RegExp(r'[\s().-]'), '');
  if (RegExp(r'^\+[1-9]\d{7,14}
  final String content;
  final ValueChanged<String> onLink;
  const _HtmlContent({required this.content, required this.onLink});
  @override
  State<_HtmlContent> createState() => _HtmlContentState();
}
class _HtmlContentState extends State<_HtmlContent> {
  late final WebViewController controller;
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri != null && uri.scheme == 'tel' && request.isMainFrame) {
            if (mounted) _showDetailPhone(context, uri.path);
            return NavigationDecision.prevent;
          }
          if (uri != null && uri.scheme == 'https' && request.isMainFrame) {
            widget.onLink(request.url);
          }
          return NavigationDecision.prevent;
        },
      ));
    controller.loadHtmlString(
      '<!doctype html><html lang="ar" dir="rtl"><head>'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>body{font-family:sans-serif;font-size:17px;line-height:1.8;'
      'padding:8px;margin:0;overflow-wrap:break-word;text-align:right;direction:rtl;}'
      'body,p,div,span,li,strong,b,em{font-family:Cairo,sans-serif!important;font-size:17px!important;line-height:1.65!important;}'
      'p{margin:0 0 16px!important;}a[href^="tel:"]{color:#075C39!important;text-decoration:underline;direction:ltr;unicode-bidi:isolate;}'
      'img,video,audio,iframe,embed{max-width:100%;}'
      'img{height:auto;}video{height:auto;}audio{width:100%;}'
      'iframe{width:100%;min-height:260px;border:0;}</style></head><body>'
      '${widget.content}'
      '<script>document.querySelectorAll("video,audio").forEach(function(m){'
      'm.setAttribute("controls","controls");m.setAttribute("preload","metadata");'
      '});</script>'
      r'<script>(function(){var w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);var nodes=[];while(w.nextNode())nodes.push(w.currentNode);nodes.forEach(function(n){if(!n.parentElement||n.parentElement.closest("a,script,style,textarea,code,pre"))return;var re=/(?<![0-9٠-٩۰-۹+])(?:\+[0-9٠-٩۰-۹]{8,15}|0[٧7۷][0-9٠-٩۰-۹]{9}|[2-9٢-٩۲-۹][0-9٠-٩۰-۹]{9})(?![0-9٠-٩۰-۹])/g;var s=n.nodeValue,m,last=0,f=document.createDocumentFragment();while((m=re.exec(s))!==null){f.appendChild(document.createTextNode(s.slice(last,m.index)));var a=document.createElement("a");a.href="tel:"+m[0];a.textContent=m[0];f.appendChild(a);last=re.lastIndex;}if(last){f.appendChild(document.createTextNode(s.slice(last)));n.parentNode.replaceChild(f,n);}});})();</script>'
      '</body></html>',
      baseUrl: 'https://www.aytamaliraq.com/',
    );
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}
class _CheckoutContent extends StatefulWidget {
  final String url;
  final ValueChanged<int> onCartCount;
  final bool allowSiteNavigation;
  final VoidCallback? onPageNotFound;
  const _CheckoutContent({super.key, required this.url, required this.onCartCount, this.allowSiteNavigation = false, this.onPageNotFound});
  @override
  State<_CheckoutContent> createState() => _CheckoutContentState();
}
class _CheckoutContentState extends State<_CheckoutContent> {
  late final WebViewController controller;
  bool _errorReported = false;
  static const _authStorage = FlutterSecureStorage();
  Future<void> _loadCheckoutWithAccount(String destination) async {
    final target = Uri.tryParse(destination);
    if (widget.allowSiteNavigation || target == null || target.scheme != 'https' ||
        !const ['www.aytamaliraq.com', 'aytamaliraq.com'].contains(target.host) ||
        !(target.path.contains('/cart') || target.path.contains('/checkout') ||
          target.queryParameters.containsKey('altaawun_qd'))) {
      await controller.loadRequest(Uri.parse(destination));
      return;
    }
    try {
      final token = await _authStorage.read(key: 'altaawun_token');
      if (token != null && token.isNotEmpty) {
        final response = await http.post(
          Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-app/v1/cart-session'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json', 'Content-Type': 'application/json'},
          body: jsonEncode({'destination': destination}),
        ).timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final payload = jsonDecode(response.body);
          final bridgeUrl = Uri.tryParse((payload['url'] ?? '').toString());
          if (bridgeUrl != null && bridgeUrl.scheme == 'https' &&
              (bridgeUrl.host == 'www.aytamaliraq.com' || bridgeUrl.host == 'aytamaliraq.com')) {
            await controller.loadRequest(bridgeUrl);
            return;
          }
        }
      }
    } catch (_) {
      // Guest checkout remains available when the account bridge is offline.
    }
    await controller.loadRequest(Uri.parse(destination));
  }
  void _reportPageError() {
    if (_errorReported || !widget.allowSiteNavigation) return;
    _errorReported = true;
    widget.onPageNotFound?.call();
  }
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('AltaawunCart', onMessageReceived: (message) {
        final count = int.tryParse(message.message);
        if (count != null && count >= 0 && mounted) widget.onCartCount(count);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (uri == null || uri.scheme != 'https') return NavigationDecision.prevent;
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final initial = Uri.tryParse(widget.url);
          if (initial == null) return NavigationDecision.prevent;
          final host = uri.host.toLowerCase();
          final sameSite = host == 'aytamaliraq.com' || host == 'www.aytamaliraq.com';
          if (!sameSite) {
            // External payment providers may be needed after the user begins checkout.
            final current = await controller.currentUrl();
            final currentPath = Uri.tryParse(current ?? '')?.path.toLowerCase() ?? '';
            final currentUri = Uri.tryParse(current ?? '');
            final isZainCash = host == 'pg-api.zaincash.iq' || host == 'pg-api-uat.zaincash.iq';
            final fromZainCash = currentUri != null &&
                const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(currentUri.host);
            final fromCheckout = currentUri != null &&
                const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
                (currentPath.contains('/checkout') || currentPath.contains('/order-pay'));
            if (isZainCash && (fromCheckout || fromZainCash)) return NavigationDecision.navigate;
            return currentPath.contains('/checkout') || currentPath.contains('/order-pay')
                ? NavigationDecision.navigate : NavigationDecision.prevent;
          }
          final path = uri.path.toLowerCase();
          if (widget.allowSiteNavigation) return NavigationDecision.navigate;
          final originalPath = initial.path.toLowerCase();
          final isOriginal = path == originalPath;
          final isCheckout = path.contains('/checkout') || path.contains('/cart') ||
              path.contains('/order-pay') || path.contains('/order-received') ||
              path.contains('/my-account') || path.contains('/wc-api/');
          final isZainReturn = path == '/wp-json/altaawun-zaincash/v1/redirect' ||
              path == '/wp-json/altaawun-zaincash/v1/redirect/';
          final isAction = isZainReturn ||
              (path == '/' && uri.queryParameters.containsKey('azc_return') && uri.queryParameters.containsKey('azc_key')) ||
              (path == '/' && const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(Uri.tryParse(await controller.currentUrl() ?? '')?.host)) ||
              (uri.queryParameters.containsKey('altaawun_qd') && uri.queryParameters.containsKey('qd_sig')) ||
              uri.queryParameters.containsKey('altaawun_cart_bridge') ||
              uri.queryParameters.containsKey('add-to-cart') ||
              uri.queryParameters.containsKey('wc-ajax') ||
              uri.queryParameters.containsKey('remove_item') ||
              uri.queryParameters.containsKey('undo_item');
          final currentUri = Uri.tryParse(await controller.currentUrl() ?? '');
          final isReturnHome = path == '/' && currentUri != null &&
              const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
              (currentUri.path.startsWith('/wp-json/altaawun-zaincash/v1/redirect') || currentUri.queryParameters.containsKey('azc_return'));
          return isOriginal || isCheckout || isAction || isReturnHome
              ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _reportPageError();
        },
        onHttpError: (error) {
          if (error.response?.statusCode == 404 || error.response?.statusCode == 410) {
            _reportPageError();
          }
        },
        onPageFinished: (url) {
          final uri = Uri.tryParse(url);
          if (uri != null && (uri.host == 'www.aytamaliraq.com' || uri.host == 'aytamaliraq.com')) {
            if (widget.allowSiteNavigation) {
              controller.runJavaScript(_slideDetailDisplayScript);
            } else {
              controller.runJavaScript(_cartWatcherScript);
              controller.runJavaScript(_appCheckoutDisplayScript);
            }
          }
        },
      ))
      ;
    _loadCheckoutWithAccount(widget.url);
  }
  // Remove unrelated site chrome only while the embedded cart/checkout is open.
  // Keep WooCommerce forms, payment gateways, and order details untouched.
  static const _slideDetailDisplayScript = r'''(function(){
    if(document.getElementById('altaawun-slide-detail-style')) return;
    var style=document.createElement('style');
    style.id='altaawun-slide-detail-style';
    style.textContent=[
      'header, footer, nav, aside, #masthead, #colophon, #secondary,',
      '.site-header, .site-footer, .elementor-location-header, .elementor-location-footer,',
      '.main-navigation, .sidebar, .widget-area, .breadcrumbs, .breadcrumb,',
      '.related-posts, .related, .comments-area, #comments, .social-share,',
      '.share-buttons, .footer-widgets, .footer-bottom, .scroll-to-top,',
      '.back-to-top, .site-info {display:none!important;}',
      'body {margin:0!important;padding:0!important;overflow-x:hidden!important;}',
      'main, article, .entry-content, .site-content, .content-area,',
      '.elementor-location-single {max-width:100%!important;width:100%!important;}',
      'img, video, iframe {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _appCheckoutDisplayScript = r'''(function(){
    var path = location.pathname.toLowerCase();
    if (!(path.includes('/cart') || path.includes('/checkout') || path.includes('/order-pay'))) return;
    if (document.getElementById('altaawun-app-checkout-style')) return;
    var style = document.createElement('style');
    style.id = 'altaawun-app-checkout-style';
    style.textContent = [
      'header.site-header, #masthead, .site-header, .elementor-location-header,',
      'footer, footer.site-footer, #colophon, .site-footer, .elementor-location-footer,',
      '#footer, .footer, .footer-area, .footer-main, .footer-bottom, .site-footer-wrap,',
      '.elementor-widget-social-icons, .social-icons, .footer-social,',
      '.site-info, .footer-widgets, .ast-footer-wrap, .site-below-footer-wrap,',
      '.sidebar, #secondary, .widget-area, .related.products, .up-sells,',
      '.woocommerce-breadcrumb, .scroll-to-top, .back-to-top {display:none!important;}',
      'body {overflow-x:hidden!important;}',
      '.site-content, .content-area, main, .woocommerce {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _cartWatcherScript = r'''(function(){
  if(window.__altaawunCartInstalled) return;
  window.__altaawunCartInstalled = true;
  var last = -1, pending;
  function parse(doc){
    var fields = Array.from(doc.querySelectorAll(
      '.woocommerce-cart-form input.qty, .wc-block-cart-items input.wc-block-components-quantity-selector__input, .wc-block-cart-items input[type="number"]'));
    if(fields.length) return fields.reduce(function(sum,el){return sum+(parseInt(el.value,10)||0);},0);
    var empty = doc.querySelector('.cart-empty, .wc-block-cart__empty-cart__title, .wc-block-cart__empty-cart');
    if(empty) return 0;
    var rows = doc.querySelectorAll('.woocommerce-cart-form .cart_item, .wc-block-cart-items__row');
    if(rows.length) return rows.length;
    return null;
  }
  function report(n){
    if(n !== null && n >= 0 && n !== last && window.AltaawunCart){
      last=n; window.AltaawunCart.postMessage(String(n));
    }
  }
  function refresh(){
    clearTimeout(pending);
    pending=setTimeout(function(){
      var current = parse(document);
      if(/\/cart\/?($|[?#])/.test(location.pathname) && current !== null){report(current);return;}
      fetch('/cart/?altaawun_cart_count=1',{credentials:'same-origin',cache:'no-store'})
        .then(function(r){if(!r.ok)throw Error('cart');return r.text();})
        .then(function(html){report(parse(new DOMParser().parseFromString(html,'text/html')));})
        .catch(function(){});
    },600);
  }
  refresh();
  if(window.jQuery){
    window.jQuery(document.body).on('added_to_cart removed_from_cart wc_fragments_refreshed updated_wc_div updated_cart_totals',refresh);
  }
  document.addEventListener('change',function(e){if(e.target.matches('input.qty'))refresh();});
  new MutationObserver(function(m){
    if(m.some(function(x){return x.addedNodes.length || x.removedNodes.length;}))refresh();
  }).observe(document.body,{childList:true,subtree:true});
})();''';
  @override
  void didUpdateWidget(covariant _CheckoutContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _loadCheckoutWithAccount(widget.url);
    }
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _autoEnterTimer;
  bool _entering = false;
  SplashRemoteConfig _splashConfig = const SplashRemoteConfig();
  File? _cachedSplashImage;
  late final DateTime _splashStartedAt;

  @override
  void initState() {
    super.initState();
    _splashStartedAt = DateTime.now();
    // Start immediately with the safe bundled artwork. WordPress changes
    // update the splash screen on next launch (or this launch if fetched fast).
    _rescheduleAutoEnter(_splashConfig.durationMs);
    unawaited(_loadSplashVisualSettings());
  }

  void _rescheduleAutoEnter(int requestedDurationMs) {
    if (!mounted || _entering) return;
    _autoEnterTimer?.cancel();
    final elapsed = DateTime.now().difference(_splashStartedAt).inMilliseconds;
    final remaining = (requestedDurationMs - elapsed).clamp(100, 8000).toInt();
    _autoEnterTimer = Timer(Duration(milliseconds: remaining), _enterApp);
  }

  Future<void> _loadSplashVisualSettings() async {
    try {
      final cached = await SplashRemoteConfig.cached();
      final savedImage = await SplashRemoteConfig.cachedImage();
      if (cached != null && mounted && !_entering) {
        setState(() {
          _splashConfig = cached;
          _cachedSplashImage = savedImage;
        });
        _rescheduleAutoEnter(cached.durationMs);
      }
    } catch (error) {
      debugPrint('Splash cached settings unavailable: $error');
    }
    try {
      // Public read-only configuration, not an authenticated account page.
      // A short timeout means offline users can still enter quickly.
      final fresh = await SplashRemoteConfig.refresh();
      if (fresh != null) {
        final savedImage = await SplashRemoteConfig.cachedImage();
        if (mounted && !_entering) {
          setState(() {
            _splashConfig = fresh;
            _cachedSplashImage = savedImage;
          });
          _rescheduleAutoEnter(fresh.durationMs);
        }
      }
    } catch (error) {
      debugPrint('Splash WordPress settings unavailable: $error');
    }
  }

  Widget _bundledSplash({BoxFit? fit}) => Image.asset(
    'assets/altaawn_school_splash_approved.jpg',
    fit: fit ?? _splashConfig.fit,
    alignment: _splashConfig.alignment,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );

  Widget _currentSplashImage({BoxFit? fit}) {
    final file = _cachedSplashImage;
    if (_splashConfig.imageUrl.isEmpty || file == null) {
      return _bundledSplash(fit: fit);
    }
    // The approved WordPress image lives on the phone. It still appears
    // immediately when the site is down, even after a device restart.
    return Image.file(
      file,
      fit: fit ?? _splashConfig.fit,
      alignment: _splashConfig.alignment,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => _bundledSplash(),
    );
  }

  void _enterApp() {
    if (!mounted || _entering) return;
    _entering = true;
    _autoEnterTimer?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const CharityShell()),
    );
  }

  @override
  void dispose() {
    _autoEnterTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
    child: Scaffold(
      body: LayoutBuilder(builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          // Draw the artwork edge-to-edge. Avoid a second colored startup
          // panel or a safe-area strip above the approved school poster.
          const ColoredBox(color: Colors.white),
          Positioned.fill(
            child: _currentSplashImage(fit: BoxFit.fill),
          ),
        ],
      )),
    ),
  );
}

class _SchoolIllustration extends StatelessWidget {
  const _SchoolIllustration();
  @override
  Widget build(BuildContext context) => Stack(children: [
    Positioned.fill(child: CustomPaint(painter: _SchoolPainter())),
    const Positioned(left: 15, bottom: 22,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 86)),
    const Positioned(right: 8, bottom: 20,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 96)),
    const Positioned(left: 55, right: 55, bottom: 8,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 48),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 52),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 46),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 50),
      ])),
  ]);
}

class _SchoolPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final wall = Paint()..color = const Color(0xFFF0D7AE);
    final outline = Paint()..color = const Color(0xFFCAAC81);
    canvas.drawRect(Rect.fromLTWH(w * .10, h * .20, w * .80, h * .52), wall);
    canvas.drawRect(Rect.fromLTWH(w * .28, h * .11, w * .44, h * .61), wall);
    canvas.drawRect(Rect.fromLTWH(w * .26, h * .10, w * .48, h * .035), outline);
    for (var i = 0; i < 7; i++) {
      final x = w * (.16 + i * .115);
      canvas.drawRect(Rect.fromLTWH(x, h * .33, w * .062, h * .13),
        Paint()..color = const Color(0xFF74B5D0));
    }
    canvas.drawRect(Rect.fromLTWH(w * .44, h * .43, w * .12, h * .29),
      Paint()..color = const Color(0xFF5E8B96));
    canvas.drawRect(Rect.fromLTWH(w * .47, h * .17, w * .06, h * .09),
      Paint()..color = red);
    canvas.drawRect(Rect.fromLTWH(w * .08, h * .71, w * .84, h * .025),
      Paint()..color = const Color(0xFFB9C49C));
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Emblem extends StatelessWidget {
  final double size;
  const _Emblem({this.size = 48});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Image.asset(
      'assets/png_style_emblem_the_same_arabic_logo_arched_em.png',
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.volunteer_activism, size: size * .7, color: red),
    ),
  );
}

class CharityShell extends StatefulWidget {
  const CharityShell({super.key});
  @override
  State<CharityShell> createState() => _CharityShellState();
}

class _CharityShellState extends State<CharityShell> with WidgetsBindingObserver {
  List<Map<String, dynamic>> _appSlides = [];
  int _slideIndex = 0;
  int _slideSeconds = 5;
  bool _slideAutoplay = true;
  Timer? _slideTimer;

  Future<void> _loadAppSlides() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/slides')).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final slides = (data['slides'] as List? ?? []).whereType<Map<String, dynamic>>().where((e) => (e['image'] ?? '').toString().startsWith('https://')).toList();
      if (!mounted) return;
      setState(() {
        _appSlides = slides;
        _slideIndex = 0;
        _slideSeconds = ((data['interval'] as num?)?.toInt() ?? 5).clamp(2, 30);
        _slideAutoplay = data['autoplay'] != false;
      });
      _restartSlideTimer();
    } catch (_) { /* Retain the existing offline banner. */ }
  }

  void _restartSlideTimer() {
    _slideTimer?.cancel();
    if (_appSlides.length < 2 || !_slideAutoplay) return;
    _slideTimer = Timer.periodic(Duration(seconds: _slideSeconds), (_) {
      if (mounted && page == 0) setState(() => _slideIndex = (_slideIndex + 1) % _appSlides.length);
    });
  }

  void _advanceSlide(int direction) {
    if (_appSlides.isEmpty) return;
    setState(() => _slideIndex = (_slideIndex + direction + _appSlides.length) % _appSlides.length);
    _restartSlideTimer();
  }

  Widget _remoteSlider() {
    final slide = _appSlides[_slideIndex];
    final url = (slide['url'] ?? '').toString();
    return Column(children: [
      SizedBox(height: 240, child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(fit: StackFit.expand, children: [
          Image.network(slide['image'].toString(), fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFE7F2EA))),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [Colors.transparent, Color(0xD9004C29)]))),
          Positioned(right: 20, top: 24, left: 80, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((slide['title'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
              Text((slide['subtitle'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 16)),
            ])),
          if (url.startsWith('https://')) Positioned(right: 18, bottom: 16,
            child: FilledButton(onPressed: () => _openSlideUrl(url),
              child: Text((slide['button'] ?? 'المزيد').toString()))),
          if (_appSlides.length > 1) ...[
            Positioned(left: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(-1), icon: const Icon(Icons.chevron_left))),
            Positioned(right: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(1), icon: const Icon(Icons.chevron_right))),
          ],
        ]),
      )),
      if (_appSlides.length > 1) Padding(padding: const EdgeInsets.only(top: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < _appSlides.length; i++)
            Container(margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _slideIndex ? 20 : 7,
              height: 7, decoration: BoxDecoration(color: i == _slideIndex ? green : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(8))),
        ])),
    ]);
  }

  int? _cartCount;
  int _cartRefreshKey = 0;
  String? _fcmToken;
  String _notificationTone = 'managed';
  Map<String, String> _managedTones = {'urgent': 'tone1', 'normal': 'tone10'};
  Future<void> _refreshManagedTones() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/tone-settings')).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      for (final kind in ['urgent', 'normal']) {
        final value = data[kind]?.toString() ?? '';
        if (const ['tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(value)) {
          _managedTones[kind] = value;
        }
      }
    } catch (e) { debugPrint('Managed tones: $e'); }
  }
  bool _notificationVibration = true;
  String _homeTileSize = 'medium';

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    // iOS notifications use APNs foreground presentation.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (_notificationTone == 'managed') await _refreshManagedTones();
    final tone = _notificationTone == 'managed' ? (_managedTones[message.data['type'] == 'urgent' ? 'urgent' : 'normal'] ?? 'default') : _notificationTone;
    final channelId = _notificationChannelPrefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    await _localNotifications.show(
      message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      message.notification?.title ?? 'جمعية التعاون الخيرية',
      message.notification?.body ?? 'لديك إشعار جديد',
      NotificationDetails(android: AndroidNotificationDetails(
        channelId, 'إشعارات الجمعية',
        importance: Importance.high, priority: Priority.high,
        playSound: true,
        sound: tone == 'default' ? null : RawResourceAndroidNotificationSound('altaawun_' + tone),
        enableVibration: _notificationVibration,
      )),
      payload: _notificationDestination(message.data) ??
          (message.data['screen'] == 'message'
            ? 'altaawun_message:${jsonEncode({
                'title': message.data['title'] ?? message.notification?.title ?? '',
                'body': message.data['body'] ?? message.notification?.body ?? '',
              })}'
            : ''),
    );
  }

  Future<void> _syncNotificationToneTopic() async {
    final tone = _notificationTone;
    final prefix = Platform.isAndroid ? 'altaawun_android_tone_' : 'altaawun_tone_';
    final desired = prefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    final messaging = FirebaseMessaging.instance;
    // Remove legacy broadcasts to prevent duplicate notifications.
    await messaging.subscribeToTopic(desired);
    for (final candidate in const ['urgent', 'news', 'soft', 'default', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15', 'managed']) {
      for (final mode in const ['_vibrate', '_silent']) {
        final topic = prefix + candidate + mode;
        if (topic != desired) await messaging.unsubscribeFromTopic(topic);
        if (Platform.isAndroid) {
          await messaging.unsubscribeFromTopic('altaawun_tone_' + candidate + mode);
        }
      }
    }
    await messaging.unsubscribeFromTopic('altaawun_updates');
  }

  Future<void> _restorePushPreferencesAndRegister() async {
    try {
      await _loadNotificationPreferences();
    } catch (error) {
      debugPrint('Push preferences load failed: $error');
    }
    if (mounted) await _setupPush();
  }

  Future<void> _loadNotificationPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      final saved = prefs.getString('notification_tone');
      _notificationTone = const ['managed', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(saved) ? saved! : 'managed';
      _notificationVibration = prefs.getBool('notification_vibration') ?? true;
    });
  }

  Future<void> _showFontPreferences() async {
    String font = selectedAppFont.value;
    String size = selectedAppFontSize.value;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('نوع الخط وحجمه'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final option in const ['Tajawal', 'Cairo', 'Almarai', 'Amiri'])
                RadioListTile<String>(
                  title: Text(option),
                  value: option,
                  groupValue: font,
                  onChanged: (value) => refresh(() => font = value ?? 'Tajawal'),
                ),
              const Divider(),
              const Text('حجم الخط'),
              for (final option in const [('small', 'صغير'), ('medium', 'متوسط'), ('large', 'كبير')])
                RadioListTile<String>(
                  title: Text(option.$2),
                  value: option.$1,
                  groupValue: size,
                  onChanged: (value) => refresh(() => size = value ?? 'medium'),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString('app_font', font);
                await prefs.setString('app_font_size', size);
                selectedAppFont.value = font;
                selectedAppFontSize.value = size;
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNotificationPreferences() async {
    await _refreshManagedTones();
    if (!mounted) return;
    String selected = _notificationTone;
    bool vibration = _notificationVibration;
    final preview = AudioPlayer();
    String? playing;
    try {
      await showDialog<void>(context: context, builder: (dialogContext) =>
        StatefulBuilder(builder: (context, update) => AlertDialog(
          title: const Text('إعدادات الإشعارات'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('استمع إلى النغمة قبل اختيارها وحفظها.'),
            for (final option in const [
              ('managed', 'إعدادات ووردبريس تلقائيًا'),
              ('tone1', '1 — عاجل'),
              ('tone10', '10 — رنين ناعم'),
              ('tone11', '11 — ثلاث نغمات'),
              ('tone12', '12 — رنين زجاجي'),
              ('tone13', '13 — أجراس هادئة'),
              ('tone14', '14 — نغمة إلكترونية'),
              ('tone15', '15 — إشعار راقٍ'),
            ]) Row(children: [
              Expanded(child: RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                title: Text(option.$2, style: const TextStyle(fontSize: 13)),
                value: option.$1, groupValue: selected,
                onChanged: (value) => update(() => selected = value ?? 'managed'),
              )),
              IconButton(
                tooltip: 'استماع',
                icon: const Icon(Icons.play_circle_outline),
                onPressed: () async {
                  await preview.stop();
                  final id = option.$1 == 'managed' ? (_managedTones['normal'] ?? 'tone10') : option.$1;
                  await preview.play(AssetSource('tones/$id.wav'));
                  update(() => playing = option.$1);
                },
              ),
              IconButton(
                tooltip: 'إيقاف',
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: playing == option.$1 ? () async {
                  await preview.stop();
                  update(() => playing = null);
                } : null,
              ),
            ]),
            SwitchListTile(title: const Text('الاهتزاز'), value: vibration,
              onChanged: (value) => update(() => vibration = value)),
            const Text('تُستخدم النغمة المختارة للإشعارات. الاهتزاز في آيفون يخضع لإعدادات النظام.',
              style: TextStyle(fontSize: 12)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('notification_tone', selected);
              await prefs.setBool('notification_vibration', vibration);
              if (!mounted) return;
              setState(() { _notificationTone = selected; _notificationVibration = vibration; });
              try { await _syncNotificationToneTopic(); } catch (e) { debugPrint('Tone topic sync: $e'); }
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            }, child: const Text('حفظ')),
          ],
        )));
    } finally {
      await preview.stop();
      await preview.dispose();
    }
  }

  bool _validNewsUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }

  String? _notificationDestination(Map<String, dynamic> data) {
    for (final key in const ['url', 'link', 'post_url', 'permalink', 'target_url', 'deeplink']) {
      final raw = (data[key] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      final value = raw.startsWith('www.') ? 'https://$raw' : raw;
      if (_validNewsUrl(value)) return value;
    }
    final id = int.tryParse((data['post_id'] ?? data['postId'] ?? data['id'] ?? '').toString());
    if (id != null && id > 0) return 'https://www.aytamaliraq.com/?p=$id';
    return null;
  }

  void _showNotificationMessage(String title, String body) {
    if (!mounted) return;
    final heading = title.trim().isEmpty ? 'إشعار من جمعية التعاون الخيرية' : title.trim();
    final fullBody = body.trim();
    // The dialog must be presented after the app has completed its first
    // frame, including when tapping a notification that cold-started it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(heading, textAlign: TextAlign.right),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .65,
            ),
            child: SingleChildScrollView(
              child: SelectionArea(
                child: Text(
                  fullBody.isEmpty ? 'لديك إشعار جديد من الجمعية.' : fullBody,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 16, height: 1.65),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    });
    // Ensure a frame is requested even when the tap arrives after startup.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _openNotificationData(Map<String, dynamic> data,
      {String? fallbackTitle, String? fallbackBody}) {
    final url = _notificationDestination(data);
    if (url != null) {
      _openNotificationUrl(url);
      return;
    }
    if ((data['screen'] ?? '').toString() == 'message' ||
        (defaultTargetPlatform == TargetPlatform.iOS && (fallbackTitle != null || fallbackBody != null))) {
      _showNotificationMessage(
        (data['title'] ?? fallbackTitle ?? '').toString(),
        (data['body'] ?? fallbackBody ?? '').toString(),
      );
    }
  }

  void _openNotificationNews(RemoteMessage message) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(_openIosNotificationFromInbox(message));
      return;
    }
    _openNotificationData(
      message.data,
      fallbackTitle: message.notification?.title,
      fallbackBody: message.notification?.body,
    );
  }

  Future<void> _openIosNotificationFromInbox(RemoteMessage message) async {
    final data = Map<String, dynamic>.from(message.data);
    final id = (data['notification_id'] ?? '').toString();
    final title = (data['title'] ?? message.notification?.title ?? '').toString().trim();
    final body = (data['body'] ?? message.notification?.body ?? '').toString().trim();
    final tapKey = id.isNotEmpty ? id : '$title|$body';
    final now = DateTime.now();
    if (tapKey == _lastIosTapKey && _lastIosTapAt != null &&
        now.difference(_lastIosTapAt!).inSeconds < 15) return;
    _lastIosTapKey = tapKey;
    _lastIosTapAt = now;
    Map<String, dynamic>? match;
    if (_notificationDestination(data) == null) {
      try {
        final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
          final items = (decoded['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final matches = items.where((item) => id.isNotEmpty
              ? _inboxId(item) == id
              : title.isNotEmpty && body.isNotEmpty &&
                (item['title'] ?? '').toString().trim() == title &&
                (item['body'] ?? '').toString().trim() == body).toList();
          if (matches.length == 1) match = matches.first;
        }
      } catch (error) {
        debugPrint('iOS notification inbox lookup: $error');
      }
    }
    if (!mounted) return;
    final readId = match == null ? id : _inboxId(match);
    if (readId.isNotEmpty) {
      setState(() => _readInbox.add(readId));
      unawaited(_saveInboxState());
    }
    _openNotificationData(match ?? data, fallbackTitle: title, fallbackBody: body);
  }

  bool _isPaymentUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    return path.contains('/cart') || path.contains('/checkout') ||
        path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
  }

  void _openNotificationUrl(String url) {
    if (!_validNewsUrl(url) || !mounted) return;
    // WP posts open in the native detail screen; other HTTPS links in-app.
    unawaited(_openSlideUrl(url));
  }

  // Open a slider destination as its actual content, not the news index.
  // WordPress posts use the native detail view; other site pages stay in-app.
  Future<void> _openSlideUrl(String url) async {
    final input = url.trim();
    final original = Uri.tryParse(input.startsWith('www.') ? 'https://$input' : input);
    if (original == null || !['http', 'https'].contains(original.scheme) ||
        original.host.isEmpty || !mounted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط الشريحة غير صالح. يرجى تصحيحه من إعدادات السلايدر.')));
      return;
    }
    final isCharitySite = ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(original.host.toLowerCase());
    final cleanParams = Map<String, String>.from(original.queryParameters)
      ..remove('preview') ..remove('preview_id') ..remove('preview_nonce');
    final uri = original.replace(scheme: 'https', queryParameters: cleanParams.isEmpty ? null : cleanParams);
    if (defaultTargetPlatform == TargetPlatform.iOS && _isPaymentUrl(uri.toString())) return;
    if (!isCharitySite) {
      setState(() { selectedItem = null; wpSelectedCategory = null; checkoutUrl = uri.toString(); _isSlideDestination = true; });
      return;
    }
    final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    final slug = segments.isEmpty ? '' : segments.last;
    final id = int.tryParse(uri.queryParameters['p'] ?? uri.queryParameters['page_id'] ?? original.queryParameters['preview_id'] ?? '');
    // Resolve legacy /index.php?p=123 and modern permalinks into native content.
    for (final type in const ['posts', 'pages']) {
      try {
        final endpoint = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/$type');
        final target = id != null && id > 0
            ? endpoint.replace(path: '${endpoint.path}/$id', queryParameters: {'_embed': '1'})
            : endpoint.replace(queryParameters: {'slug': slug, '_embed': '1'});
        if (id == null && (slug.isEmpty || slug == 'index.php')) continue;
        final response = await http.get(target).timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final Map<String, dynamic>? item = data is Map
            ? Map<String, dynamic>.from(data)
            : data is List && data.isNotEmpty && data.first is Map
                ? Map<String, dynamic>.from(data.first as Map) : null;
        if (item != null && mounted) {
          _openNewsPost(item);
          return;
        }
      } catch (error) {
        debugPrint('Slider $type lookup: $error');
      }
    }
    if (!mounted) return;
    // Custom WordPress content types may not be exposed by the standard
    // posts/pages endpoints. Show the linked content in a focused in-app view.
    setState(() {
      selectedItem = null;
      wpSelectedCategory = null;
      checkoutUrl = uri.toString();
      _isSlideDestination = true;
    });
  }

  Timer? _nativeTapTimer;
  bool _nativeTapReading = false;
  String _lastIosTapKey = '';
  DateTime? _lastIosTapAt;

  Future<void> _consumeNativeIosTap() async {
    if (!mounted || _nativeTapReading || defaultTargetPlatform != TargetPlatform.iOS) return;
    _nativeTapReading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString('altaawun_native_tap');
      if (raw == null || !mounted) return;
      await prefs.remove('altaawun_native_tap');
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (mounted) await _openIosNotificationFromInbox(RemoteMessage(data: data));
    } catch (error) {
      debugPrint('Native iOS tap: $error');
    } finally {
      _nativeTapReading = false;
    }
  }

  void _consumeIosTap() {
    if (!mounted || _pendingIosTap.value == null) return;
    final message = _pendingIosTap.value!;
    _pendingIosTap.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotificationNews(message);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onLocalNotificationTap() {
    final payload = notificationTapUrl.value;
    if (payload == null || payload.isEmpty) return;
    notificationTapUrl.value = null;
    if (payload.startsWith('altaawun_message:')) {
      try {
        final decoded = jsonDecode(payload.substring('altaawun_message:'.length));
        if (decoded is Map) {
          _showNotificationMessage(
            (decoded['title'] ?? '').toString(),
            (decoded['body'] ?? '').toString(),
          );
          return;
        }
      } catch (error) {
        debugPrint('Invalid notification message payload: $error');
      }
      return;
    }
    _openNotificationUrl(payload);
  }


  List<Map<String, dynamic>> _inbox = [];
  Set<String> _readInbox = {};
  Set<String> _hiddenInbox = {};
  bool _inboxBusy = false;
  String _inboxId(Map<String, dynamic> item) => (item['notification_id'] ?? '').toString();
  int get _unreadInbox => _inbox.where((item) => !_readInbox.contains(_inboxId(item)) && !_hiddenInbox.contains(_inboxId(item))).length;
  Future<void> _refreshInbox() async {
    if (_inboxBusy) return;
    _inboxBusy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _readInbox = (prefs.getStringList('inbox_read_v1') ?? []).toSet();
      _hiddenInbox = (prefs.getStringList('inbox_hidden_v1') ?? []).toSet();
      final cached = prefs.getString('inbox_cache_v1');
      if (cached != null && mounted) {
        setState(() => _inbox = (jsonDecode(cached) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
      }
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final items = (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).where((e) => _inboxId(e).isNotEmpty).toList();
      await prefs.setString('inbox_cache_v1', jsonEncode(items));
      if (mounted) setState(() => _inbox = items);
    } catch (error) {
      debugPrint('Inbox refresh: $error');
    } finally {
      _inboxBusy = false;
    }
  }
  Future<void> _saveInboxState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('inbox_read_v1', _readInbox.toList());
    await prefs.setStringList('inbox_hidden_v1', _hiddenInbox.toList());
  }
  Widget _inboxIcon() => Badge(
    isLabelVisible: _unreadInbox > 0,
    label: Text(_unreadInbox.toString()),
    child: const Icon(Icons.notifications_outlined, color: green),
  );
  Future<void> _showInbox() async {
    await _refreshInbox();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (context, refreshDialog) {
        final items = _inbox.where((e) => !_hiddenInbox.contains(_inboxId(e))).toList();
        return AlertDialog(
          title: const Text('الإشعارات'),
          content: SizedBox(width: 420, height: 420, child: items.isEmpty
            ? const Center(child: Text('لا توجد إشعارات'))
            : ListView.builder(itemCount: items.length, itemBuilder: (_, index) {
                final item = items[index];
                final id = _inboxId(item);
                final read = _readInbox.contains(id);
                final image = (item['image'] ?? '').toString();
                final date = DateTime.tryParse((item['created_at'] ?? '').toString())?.toLocal();
                return ListTile(
                  leading: image.isEmpty ? Icon(read ? Icons.notifications_none : Icons.notifications_active, color: green)
                    : Image.network(image, width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.notifications)),
                  title: Text((item['title'] ?? '').toString(), style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)),
                  subtitle: Text('${item['body'] ?? ''}\n${date?.toString().split('.').first ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () {
                    setState(() => _hiddenInbox.add(id));
                    refreshDialog(() {});
                    unawaited(_saveInboxState());
                  }),
                  onTap: () {
                    setState(() => _readInbox.add(id));
                    unawaited(_saveInboxState());
                    Navigator.of(dialogContext).pop();
                    _openNotificationData(item);
                  },
                );
              })),
          actions: [
            TextButton(onPressed: () {
              setState(() => _readInbox.addAll(items.map(_inboxId)));
              refreshDialog(() {});
              unawaited(_saveInboxState());
            }, child: const Text('تحديد الكل كمقروء')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إغلاق')),
          ],
        );
      },
    ));
  }

  String _pushDiagnostic = 'جاري تسجيل الجهاز للإشعارات';
  bool _pushSetupRunning = false;
  bool _pushListenersRegistered = false;
  bool _pushTopicReady = false;
  Timer? _pushRetryTimer;
  int _pushRetryCount = 0;

  void _schedulePushRetry() {
    if (!mounted || defaultTargetPlatform != TargetPlatform.iOS || _pushRetryCount >= 5) return;
    _pushRetryTimer?.cancel();
    _pushRetryCount++;
    _pushRetryTimer = Timer(Duration(seconds: 15 * _pushRetryCount), () {
      if (mounted) unawaited(_setupPush());
    });
  }

  Future<void> _handleInitialPush(FirebaseMessaging messaging) async {
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openNotificationNews(initial);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    } catch (error) {
      debugPrint('Initial push lookup failed: $error');
    }
  }

  Future<void> _setupPush() async {
    if (_pushSetupRunning) return;
    _pushSetupRunning = true;
    _pushTopicReady = false;
    if (mounted) setState(() => _pushDiagnostic = 'جاري تهيئة Firebase');
    try {
      // A failed Firebase startup must not permanently prevent push setup.
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      debugPrint('Notification authorization: ${permission.authorizationStatus}');
      if (mounted) setState(() => _pushDiagnostic = 'صلاحية الإشعارات: ${permission.authorizationStatus}');
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true, badge: true, sound: true,
        );
      }
      // Register listeners before APNs registration completes.
      if (!_pushListenersRegistered) {
        _pushListenersRegistered = true;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          await _registerEarlyIosTaps();
        } else {
          FirebaseMessaging.onMessageOpenedApp.listen(_openNotificationNews);
          unawaited(_handleInitialPush(messaging));
        }
        messaging.onTokenRefresh.listen((value) {
          if (!mounted) return;
          setState(() => _fcmToken = value);
          unawaited(_syncNotificationToneTopic().catchError((Object error) {
            debugPrint('Push topic refresh failed: $error');
          }));
        });
        FirebaseMessaging.onMessage.listen((message) {
          if (!mounted) return;
          unawaited(_refreshInbox());
          if (defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_showForegroundNotification(message));
          }
          final url = _notificationDestination(message.data);
          final isMessage = (message.data['screen'] ?? '').toString() == 'message';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(message.notification?.title ?? 'إشعار جديد من الجمعية'),
            action: (url == null && !isMessage) ? null : SnackBarAction(
              label: isMessage && url == null ? 'عرض الرسالة' : 'قراءة الخبر',
              onPressed: () => _openNotificationNews(message),
            ),
          ));
        });
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // APNs registration is asynchronous on real iPhones. FCM token/topic
        // calls before the APNs token exists can fail and abort setup.
        String? apnsToken;
        for (var attempt = 0; attempt < 12; attempt++) {
          apnsToken = await messaging.getAPNSToken();
          if (apnsToken != null) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (apnsToken == null) {
          debugPrint('APNs token unavailable; check iOS signing and push entitlement');
          if (mounted) setState(() => _pushDiagnostic = 'تعذر تسجيل APNs. تحقق من اتصال الجهاز وأعد المحاولة.');
          return;
        }
        if (mounted) setState(() => _pushDiagnostic = 'تم تسجيل APNs؛ جاري طلب FCM');
      }
      final token = await messaging.getToken();
      if (mounted) setState(() { _fcmToken = token; _pushDiagnostic = token == null ? 'لم يُصدر Firebase رمز FCM' : 'تم تسجيل الجهاز بنجاح'; });
      if (token != null && token.isNotEmpty) {
        await _syncNotificationToneTopic();
        _pushTopicReady = true;
        _pushRetryCount = 0;
        _pushRetryTimer?.cancel();
      }
      // Foreground/tap/token listeners registered before APNs token retrieval.
    } catch (e) {
      debugPrint('FCM initialization: $e');
      if (mounted) setState(() => _pushDiagnostic = 'فشل تسجيل الإشعارات: $e');
    } finally {
      _pushSetupRunning = false;
      if (!_pushTopicReady) _schedulePushRetry();
    }
  }
  DateTime? _lastCategoryFetch;
  static const _refreshInterval = Duration(hours: 6);
  bool _fetchingCategories = false;
  int page = 0;
  final names = const ['الرئيسية', 'كفالة الأيتام', 'المدرسة والتعليم', 'التبرعات والمساهمات', 'الأخبار والأنشطة', 'الصور والفيديوهات', 'عن الجمعية', 'حسابي'];
  static const _defaultCategoryOrder = [2, 1, 3, 5, 4, 6];
  static const _categoryLabels = {
    2: 'المدرسة والتعليم', 1: 'كفالة الأيتام',
    3: 'التبرعات والمساهمات', 5: 'الصور والفيديوهات',
    4: 'الأخبار والأنشطة', 6: 'عن الجمعية',
  };
  static const _categoryIcons = {
    2: Icons.school, 1: Icons.groups, 3: Icons.volunteer_activism,
    5: Icons.photo_library, 4: Icons.article, 6: Icons.menu_book,
  };
  List<int> categoryOrder = List.of(_defaultCategoryOrder);
  Set<int> hiddenCategories = {};
  Map<int, String> customCategories = {};
  int? customPage;
  List<Map<String, dynamic>> wpCategories = [];
  List<String> wpCategoryOrder = [];
  Set<String> wpHiddenCategories = {};
  Map<String, int> wpCategoryColors = {};
  Map<String, int> wpCategoryTextColors = {};
  Map<String, int> wpCategoryIconColors = {};
  Map<String, dynamic> remoteTileSettings = {};
  static const _remoteIcons = <String, IconData>{'school': Icons.school, 'groups': Icons.groups, 'favorite': Icons.favorite, 'volunteer_activism': Icons.volunteer_activism, 'article': Icons.article, 'photo_library': Icons.photo_library, 'menu_book': Icons.menu_book, 'home': Icons.home, 'campaign': Icons.campaign, 'public': Icons.public, 'local_library': Icons.local_library, 'auto_stories': Icons.auto_stories};
  Map<String,dynamic> _remoteTile(Map<String,dynamic> category) { final value=remoteTileSettings[_wpKey(category)]; return value is Map ? Map<String,dynamic>.from(value) : {}; }
  Color? _remoteColor(dynamic value) { if(value is! String || value.length!=7 || !value.startsWith('#')) return null; final digits=int.tryParse(value.substring(1),radix:16); return digits==null ? null : Color(0xFF000000 | digits); }
  double _remoteSize(dynamic value,double fallback,double min,double max) => value is num ? value.toDouble().clamp(min,max) : fallback;
  Widget _remoteTileIcon(Map<String,dynamic> category,double fallback) {
    final tile=_remoteTile(category); final size=_remoteSize(tile['icon_size'],fallback,24,100);
    final color=Color(wpCategoryIconColors[_wpKey(category)] ?? 0xFF075C39);
    final url=tile['image_url'];
    final fallbackIcon=Icon(_remoteIcons[tile['icon']] ?? _categoryIcon(category['name'].toString()),size:size,color:color);
    if(url is String && url.startsWith('https://')) return Image.network(url,width:size,height:size,fit:BoxFit.contain,errorBuilder:(_,__,___)=>fallbackIcon);
    return fallbackIcon;
  }
  Future<void> _loadRemoteTiles() async {
    try {
      final response=await http.get(Uri.parse('$_site/wp-json/altaawun/v1/tiles')).timeout(const Duration(seconds:12));
      if(response.statusCode!=200)return;
      final decoded=jsonDecode(utf8.decode(response.bodyBytes));
      if(decoded is! Map)return;
      final settings=Map<String,dynamic>.from(decoded);
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString('altaawun_remote_tiles',jsonEncode(settings));
      if(mounted)setState(()=>remoteTileSettings=settings);
    } catch (_) {}
  }
  Future<void> _restoreRemoteTiles() async {
    final prefs=await SharedPreferences.getInstance();
    try {
      final cached=jsonDecode(prefs.getString('altaawun_remote_tiles') ?? '{}');
      if(cached is Map && mounted)setState(()=>remoteTileSettings=Map<String,dynamic>.from(cached));
    } catch (_) {}
    await _loadRemoteTiles();
  }

  static const _textColors = <Color>[
    Color(0xFF111111), Color(0xFF00552F), Color(0xFF9B1C1C),
    Color(0xFF163C8C), Color(0xFF663399), Color(0xFFFFFFFF),
  ];
  static const _tileColors = <Color>[
    Color(0xFFE3F2E9), Color(0xFFCDE7D8), Color(0xFFF8F7F1),
  ];
  Color _tileColor(Map<String, dynamic> category) {
    final custom = wpCategoryColors[_wpKey(category)];
    if (custom != null) return Color(custom);
    final index = _orderedWpCategories.indexOf(category);
    return _tileColors[(index < 0 ? 0 : index) % _tileColors.length];
  }
  String _wpKey(Map<String, dynamic> c) => '${c['type']}:${c['id']}';
  List<Map<String, dynamic>> get _orderedWpCategories {
    final items = [...wpCategories]..sort((a,b) {
      final ai=wpCategoryOrder.indexOf(_wpKey(a));
      final bi=wpCategoryOrder.indexOf(_wpKey(b));
      if(ai<0 && bi<0) return 0;
      if(ai<0) return 1;
      if(bi<0) return -1;
      return ai.compareTo(bi);
    });
    return items.where((c)=>!wpHiddenCategories.contains(_wpKey(c))).toList();
  }
  bool wpLoading = true;
  String? wpError;
  int? wpSelectedCategory;
  String? wpSelectedTitle;
  String wpSelectedType = 'category';
  Map<String, dynamic>? selectedItem;
  String? checkoutUrl;
  bool _isSlideDestination = false;
  bool _quickDonationOpen = false;
  static const String _site = 'https://aytamaliraq.com';

  Future<void> _loadWordPressCategories({bool silent = false}) async {
    if (_fetchingCategories) return;
    if (silent && _lastCategoryFetch != null &&
        DateTime.now().difference(_lastCategoryFetch!) < _refreshInterval) return;
    _fetchingCategories = true;
    if (!silent && mounted) setState(() { wpLoading = true; wpError = null; });
    try {
      final response = await http.get(
        Uri.parse('$_site/wp-json/altaawun/v1/categories'),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['categories'] is! List) {
        throw const FormatException('Invalid categories response');
      }
      final categories = <Map<String, dynamic>>[];
      for (final item in decoded['categories'] as List) {
        if (item is Map && item['id'] is num && item['name'] is String) {
          categories.add({'id': (item['id'] as num).toInt(), 'name': item['name'] as String, 'type': item['type'] == 'product_cat' ? 'product_cat' : 'category'});
        }
      }
      _lastCategoryFetch = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wp_categories_cache', jsonEncode(categories));
      if (!mounted) return;
      setState(() { wpCategories = categories; wpLoading = false; wpError = null; });
    } catch (_) {
      if (!mounted) return;
      if (!silent || wpCategories.isEmpty) {
        setState(() { wpError = 'تعذر تحميل تصنيفات الجمعية. تحقق من الاتصال بالإنترنت وحاول مرة أخرى.'; wpLoading = false; });
      }
    } finally {
      _fetchingCategories = false;
    }
  }

  void _openWordPressCategory(int id, String title, String type) {
    setState(() { selectedItem = null; checkoutUrl = null; wpSelectedCategory = id; wpSelectedTitle = title; wpSelectedType = type; page = 0; customPage = null; });
  }

  String _plainText(String html) => html
      .replaceAll('&amp;#', '&#')
      .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|[0-9]+);?'), (match) {
        final value = match.group(1)!;
        final code = value.startsWith('x')
            ? int.tryParse(value.substring(1), radix: 16)
            : int.tryParse(value);
        if (code == null || code < 32 || code > 0x10FFFF ||
            (code >= 0xD800 && code <= 0xDFFF)) return match.group(0)!;
        return String.fromCharCode(code);
      })
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&nbsp;', ' ');

  Widget _inAppDetails() {
    final item = selectedItem!;
    final isProduct = wpSelectedType == 'product_cat';
    final title = isProduct ? (item['name'] ?? '').toString()
        : _plainText((item['title']?['rendered'] ?? '').toString());
    final content = isProduct ? (item['full_description'] ?? item['description'] ?? '').toString()
        : (item['content']?['rendered'] ?? '').toString();
    final image = isProduct ? (item['image'] ?? '').toString() : _postImage(item);
    final price = (item['price'] ?? '').toString();
    final link = (item['link'] ?? '').toString();
    final uri = Uri.tryParse(link);
    final valid = uri != null && uri.scheme == 'https' &&
        (uri.host == 'aytamaliraq.com' || uri.host == 'www.aytamaliraq.com');
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextButton.icon(onPressed: () => setState(() => selectedItem = null),
        icon: const Icon(Icons.arrow_forward), label: Text(page == 4 && wpSelectedCategory == null ? 'العودة إلى الأخبار' : 'العودة إلى التصنيف')),
      if (image.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(14),
        child: Image.network(image, height: 240, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported, size: 60))),
      const SizedBox(height: 12),
      if (!isProduct) const Padding(padding: EdgeInsets.only(bottom: 10),
        child: Text('تفاصيل الخبر', style: TextStyle(fontSize: 16, color: green, fontWeight: FontWeight.bold))),
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.35)),
      if (price.isNotEmpty && defaultTargetPlatform != TargetPlatform.iOS) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(_plainText(price), style: const TextStyle(fontSize: 19, color: green))),
      if (content.isNotEmpty && isProduct) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: _DetailText(_plainText(content))),
      if (content.isNotEmpty && !isProduct) SizedBox(height: MediaQuery.sizeOf(context).height * 0.72, child: _HtmlContent(content: content, onLink: (url) {
        final uri = Uri.tryParse(url);
        if (uri == null || uri.scheme != 'https') return;
        if (uri.host != 'aytamaliraq.com' && uri.host != 'www.aytamaliraq.com') return;
        final path = uri.path.toLowerCase();
        final isDonation = path.contains('/checkout') || path.contains('/cart') ||
            path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
        if (isDonation && defaultTargetPlatform != TargetPlatform.iOS) setState(() => checkoutUrl = url);
      })),
      if (isProduct && defaultTargetPlatform != TargetPlatform.iOS) FilledButton.icon(
        onPressed: valid ? () async {
          final productId = int.tryParse((item['id'] ?? '').toString());
          final productType = (item['type'] ?? 'simple').toString();
          // Simple sponsorships go directly to the cart, not to a full
          // WordPress product page containing unrelated links and products.
          final isSponsorship = RegExp(r'يتيم|يتيمة|أيتام|ايتام|كفال|orphan|sponsor', caseSensitive: false).hasMatch('$title ${wpSelectedTitle ?? ""}');
          int months = 1;
          if (isSponsorship && productId != null && productId > 0 && productType == 'simple') {
            final choice = await showDialog<int>(context: context, builder: (ctx) => SimpleDialog(
              title: const Text('اختر مدة الكفالة'),
              children: [for (final m in [1, 3, 6, 12]) SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, m),
                child: Text(m == 1 ? 'شهر واحد' : m == 12 ? 'سنة كاملة' : '$m أشهر'))],
            ));
            if (choice == null || !mounted) return;
            months = choice;
          }
          final target = productId != null && productId > 0 && productType == 'simple'
              ? 'https://www.aytamaliraq.com/cart/?add-to-cart=$productId&quantity=$months'
              : link;
          setState(() => checkoutUrl = target);
        } : null,
        icon: const Icon(Icons.volunteer_activism_outlined), label: const Text('اختيار الكفالة وإضافتها للسلة')),
    ]);
  }

  Widget _inAppCheckout() => Column(children: [
    TextButton.icon(onPressed: () => setState(() => checkoutUrl = null),
      icon: const Icon(Icons.arrow_forward), label: const Text('العودة إلى التطبيق')),
    Expanded(child: _CheckoutContent(key: ValueKey('$checkoutUrl/$_isSlideDestination'), url: checkoutUrl ?? 'https://www.aytamaliraq.com/cart/', allowSiteNavigation: _isSlideDestination, onPageNotFound: () {
      if (!mounted || !_isSlideDestination) return;
      setState(() { checkoutUrl = null; _isSlideDestination = false; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر العثور على الصفحة أو الخبر')));
    }, onCartCount: (count) {
      if (mounted && _cartCount != count) setState(() => _cartCount = count);
    })),
  ]);

  String _postImage(dynamic post) {
    if (post is! Map) return '';
    final direct = (post['featured_image_url'] ?? '').toString();
    if (direct.isNotEmpty) return direct;
    final embedded = post['_embedded'];
    if (embedded is Map) {
      final media = embedded['wp:featuredmedia'];
      if (media is List && media.isNotEmpty && media.first is Map) {
        final image = (media.first['source_url'] ?? '').toString();
        if (image.isNotEmpty) return image;
      }
    }
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    final match = RegExp(r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)''',
      caseSensitive: false).firstMatch(content);
    final src = (match?.group(1) ?? '').replaceAll('&amp;', '&');
    if (src.isEmpty) {
      final youtube = RegExp(
        r'''(?:youtube\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})''',
        caseSensitive: false).firstMatch(content.replaceAll('&amp;', '&'));
      if (youtube != null) return 'https://img.youtube.com/vi/${youtube.group(1)}/hqdefault.jpg';
    }
    if (src.startsWith('//')) return 'https:$src';
    if (src.startsWith('/')) return '$_site$src';
    return src.startsWith('https://') || src.startsWith('http://') ? src : '';
  }

  bool _postHasVideo(dynamic post) {
    if (post is! Map) return false;
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    return RegExp(r'<video\b|<iframe\b|youtube\.com|youtu\.be|vimeo\.com|\.mp4',
      caseSensitive: false).hasMatch(content);
  }

  String _selectedCategoryImage() {
    for (final category in wpCategories) {
      if (category['id'] == wpSelectedCategory &&
          category['type'] == wpSelectedType) {
        return (category['image'] ?? '').toString();
      }
    }
    return '';
  }

  Widget _wordPressPosts() {
    final id = wpSelectedCategory!;
    final isProducts = wpSelectedType == 'product_cat';
    return FutureBuilder<http.Response>(
      key: ValueKey(id),
      future: http.get(Uri.parse(isProducts
        ? '$_site/wp-json/altaawun/v1/products?category=$id'
        : '$_site/wp-json/wp/v2/posts?categories=$id&per_page=30&_embed=1')).timeout(const Duration(seconds: 15)),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || snapshot.data?.statusCode != 200) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('تعذر تحميل مقالات هذا التصنيف'),
            TextButton(onPressed: () => setState(() {}), child: const Text('إعادة المحاولة')),
            TextButton(onPressed: () => go(0), child: const Text('العودة للرئيسية')),
          ]));
        }
        try {
          final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
          final posts = isProducts ? (decoded['products'] as List) : (decoded as List);
          return ListView(children: [
            ListTile(
              leading: _selectedCategoryImage().isNotEmpty
                  ? ClipRRect(borderRadius: BorderRadius.circular(8),
                      child: Image.network(_selectedCategoryImage(), width: 62,
                        height: 62, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(Icons.folder)))
                  : const Icon(Icons.folder_outlined, color: green),
              title: Text(wpSelectedTitle ?? 'التصنيف',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 21)),
              trailing: IconButton(icon: const Icon(Icons.home), onPressed: () => go(0))),
            if (posts.isEmpty) const Padding(
              padding: EdgeInsets.all(28), child: Center(child: Text('لا توجد مقالات في هذا التصنيف حاليًا'))),
            for (final post in posts) ...[
              InkWell(
                onTap: () => setState(() => selectedItem = Map<String, dynamic>.from(post as Map)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 94, height: 82,
                        child: Stack(children: [
                          Positioned.fill(child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: (isProducts ? (post['image'] ?? '').toString() : _postImage(post)).isNotEmpty
                              ? Image.network(isProducts ? (post['image'] ?? '').toString() : _postImage(post),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined, color: green))
                              : const Icon(Icons.image_outlined, color: green),
                          )),
                          if (!isProducts && _postHasVideo(post))
                            const Positioned(bottom: 4, right: 4,
                              child: Icon(Icons.play_circle_fill, color: Colors.white, size: 26)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isProducts ? (post['name'] ?? '').toString()
                              : _plainText((post['title']?['rendered'] ?? '').toString()),
                            maxLines: 3, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.3)),
                          const SizedBox(height: 7),
                          Text(isProducts ? (post['price'] ?? '').toString()
                              : (wpSelectedTitle ?? 'أخبار'),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          if (!isProducts && (post['date'] ?? '').toString().isNotEmpty)
                            Text((post['date'] ?? '').toString().split('T').first,
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, indent: 14, endIndent: 14),
            ],
          ]);
        } catch (_) {
          return const Center(child: Text('تعذر قراءة بيانات المقالات'));
        }
      },
    );
  }
  String _labelFor(int id) => customCategories[id] ?? _categoryLabels[id] ?? 'تصنيف';

  @override
  void initState() {
    super.initState();
    unawaited(_refreshInbox());
    _loadAppSlides();
    _loadCategorySettings();
    _restoreRemoteTiles();
    // Restore the saved topic preference before subscribing to Firebase topics.
    unawaited(_restorePushPreferencesAndRegister());
    _pendingIosTap.addListener(_consumeIosTap);
    _consumeIosTap();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_consumeNativeIosTap()));
      _nativeTapTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          unawaited(_consumeNativeIosTap());
        }
      });
    }
    notificationTapUrl.addListener(_onLocalNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLocalNotificationTap());
    WidgetsBinding.instance.addObserver(this);
    _loadCachedWordPressCategories();
  }

  Future<void> _loadCachedWordPressCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('wp_categories_cache');
    if (cached != null) {
      try {
        final items = jsonDecode(cached) as List;
        if (mounted) {
          setState(() {
            wpCategories = items.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            wpLoading = false;
          });
        }
      } catch (_) {}
    }
    await _loadWordPressCategories(silent: cached != null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshInbox());
      _loadWordPressCategories(silent: true);
      _loadRemoteTiles();
      // APNs may register after the first startup attempt; retry on resume.
      if (!_pushSetupRunning && (_fcmToken == null || defaultTargetPlatform == TargetPlatform.iOS)) {
        _pushRetryCount = 0;
        unawaited(_setupPush());
      }
    }
  }

  @override
  void dispose() {
    _slideTimer?.cancel();
    _pushRetryTimer?.cancel();
    _nativeTapTimer?.cancel();
    _pendingIosTap.removeListener(_consumeIosTap);
    notificationTapUrl.removeListener(_onLocalNotificationTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    // Reset legacy saved tile overrides once (including former yellow).
    // Subsequent manual customization remains persistent.
    if (!(prefs.getBool('home_palette_nov2026_migrated') ?? false)) {
      await prefs.remove('home_wp_category_colors');
      await prefs.remove('home_wp_category_text_colors');
      await prefs.remove('home_wp_category_icon_colors');
      await prefs.setBool('home_palette_nov2026_migrated', true);
    }
    final savedOrder = prefs.getStringList('home_category_order');
    final savedTileSize = prefs.getString('home_tile_size') ?? 'medium';
    final parsed = savedOrder?.map(int.tryParse).whereType<int>().toList();
    final savedHidden = prefs.getStringList('home_category_hidden') ?? [];
    final savedCustom = prefs.getStringList('home_custom_categories') ?? [];
    final custom = <int, String>{};
    for (final item in savedCustom) {
      final separator = item.indexOf('|');
      if (separator < 0) continue;
      final id = int.tryParse(item.substring(0, separator));
      final name = item.substring(separator + 1).trim();
      if (id != null && id >= 100 && name.isNotEmpty) custom[id] = name;
    }
    if (!mounted) return;
    setState(() {
      _homeTileSize = ['small', 'medium', 'large'].contains(savedTileSize) ? savedTileSize : 'medium';
      wpCategoryOrder = prefs.getStringList('home_wp_category_order') ?? [];
      wpHiddenCategories = (prefs.getStringList('home_wp_category_hidden') ?? []).toSet();
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_colors') ?? '{}') as Map;
        wpCategoryColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_text_colors') ?? '{}') as Map;
        wpCategoryTextColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryTextColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_icon_colors') ?? '{}') as Map;
        wpCategoryIconColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryIconColors = {}; }
      customCategories = custom;
      final valid = {..._defaultCategoryOrder, ...custom.keys};
      if (parsed != null && parsed.toSet().length == parsed.length &&
          parsed.toSet().containsAll(valid) && valid.containsAll(parsed)) {
        categoryOrder = parsed;
      } else {
        categoryOrder = [..._defaultCategoryOrder, ...custom.keys];
      }
      hiddenCategories = savedHidden.map(int.tryParse).whereType<int>()
          .where(valid.contains).toSet();
    });
  }

  Future<void> _saveCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('home_tile_size', _homeTileSize);
    await prefs.setStringList('home_wp_category_order', wpCategoryOrder);
    await prefs.setStringList('home_wp_category_hidden', wpHiddenCategories.toList());
    await prefs.setString('home_wp_category_colors', jsonEncode(wpCategoryColors));
    await prefs.setString('home_wp_category_text_colors', jsonEncode(wpCategoryTextColors));
    await prefs.setString('home_wp_category_icon_colors', jsonEncode(wpCategoryIconColors));
    await prefs.setStringList('home_category_order',
        categoryOrder.map((id) => '$id').toList());
    await prefs.setStringList('home_category_hidden',
        hiddenCategories.map((id) => '$id').toList());
    await prefs.setStringList('home_custom_categories',
        customCategories.entries.map((e) => '${e.key}|${e.value}').toList());
  }

  void _addCategoryInline(String value, StateSetter refreshSheet) {
    final name = value.trim();
    if (name.isEmpty) return;
    final id = customCategories.keys.fold<int>(99, (max, x) => x > max ? x : max) + 1;
    refreshSheet(() {
      customCategories[id] = name;
      categoryOrder.add(id);
    });
    if (mounted) setState(() {});
    _saveCategorySettings();
  }

  void _openCustomCategory(int id) {
    setState(() { customPage = id; page = 0; });
  }

  Future<Color?> _pickCustomColor(Color initial, String title) async {
    HSVColor selected = HSVColor.fromColor(initial);
    return showDialog<Color>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 64,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: selected.toColor(),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
              ),
              const SizedBox(height: 12),
              const Text('درجة اللون'),
              Slider(
                value: selected.hue,
                min: 0, max: 360,
                onChanged: (value) => refresh(() => selected = selected.withHue(value)),
              ),
              const Text('قوة اللون'),
              Slider(
                value: selected.saturation,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withSaturation(value)),
              ),
              const Text('الإضاءة'),
              Slider(
                value: selected.value,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withValue(value)),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected.toColor()),
              child: const Text('حفظ اللون'),
            ),
          ],
        ),
      ),
    );
  }

  void _manageCategories() {
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final items = [...wpCategories]..sort((a,b) {
            final ai=wpCategoryOrder.indexOf(_wpKey(a));
            final bi=wpCategoryOrder.indexOf(_wpKey(b));
            if(ai<0 && bi<0) return 0;
            if(ai<0) return 1;
            if(bi<0) return -1;
            return ai.compareTo(bi);
          });
          return SafeArea(child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .76,
            child: Column(children: [
              const Padding(padding: EdgeInsets.all(12), child: Text(
                'تخصيص الواجهة الرئيسية',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('اختر من تصنيفات WordPress الموجودة فقط، واسحب لتغيير ترتيب ظهورها في الصفحة الرئيسية.')),
              Padding(padding: const EdgeInsets.all(12), child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value:'small',label:Text('صغير')),
                  ButtonSegment(value:'medium',label:Text('متوسط')),
                  ButtonSegment(value:'large',label:Text('كبير')),
                ],
                selected: {_homeTileSize},
                onSelectionChanged: (values) {
                  refreshSheet(() => _homeTileSize = values.first);
                  setState(() {});
                  _saveCategorySettings();
                },
              )),
              Expanded(child: items.isEmpty
                ? const Center(child: Text('لا توجد تصنيفات محمّلة من WordPress. افتح تصنيفات التطبيق لتحديثها.'))
                : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorder: (oldIndex,newIndex) {
                    if(newIndex>oldIndex) newIndex--;
                    final moved=items.removeAt(oldIndex);
                    items.insert(newIndex,moved);
                    refreshSheet(() => wpCategoryOrder=items.map(_wpKey).toList());
                    setState(() {});
                    _saveCategorySettings();
                  },
                  itemBuilder: (context,index) {
                    final item=items[index];
                    final key=_wpKey(item);
                    return ListTile(
                      key: ValueKey(key),
                      leading: ReorderableDragStartListener(
                        index:index, child:const Icon(Icons.drag_handle,color:green)),
                      title: Text(item['name'] as String),
                      subtitle: Text(item['type']=='product_cat'?'تصنيف منتجات':'تصنيف مقالات'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'اختيار لون المربع',
                          icon: Icon(Icons.palette, color: Color(wpCategoryColors[key] ?? 0xFF006633)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryColors[key] ?? 0xFFE3F2E9),
                              'لون خلفية المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الكتابة',
                          icon: Icon(Icons.format_color_text, color: Color(wpCategoryTextColors[key] ?? 0xFF075C39)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryTextColors[key] ?? 0xFF075C39),
                              'لون كتابة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryTextColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الأيقونة',
                          icon: Icon(Icons.auto_awesome, color: Color(wpCategoryIconColors[key] ?? 0xFF00642D)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryIconColors[key] ?? 0xFF00642D),
                              'لون أيقونة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryIconColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        Switch(
                        value: !wpHiddenCategories.contains(key),
                        onChanged: (visible) {
                          refreshSheet(() {
                            if(visible) {wpHiddenCategories.remove(key);}
                            else {wpHiddenCategories.add(key);}
                          });
                          setState(() {});
                          _saveCategorySettings();
                        },
                      ),
                      ]),
                    );
                  },
                )),
              Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                TextButton(onPressed: () {
                  refreshSheet(() {
                    wpCategoryOrder=[];
                    wpHiddenCategories.clear();
                    _homeTileSize='medium';
                    wpCategoryColors.clear();
                    wpCategoryTextColors.clear();
                    wpCategoryIconColors.clear();
                  });
                  setState(() {});
                  _saveCategorySettings();
                }, child: const Text('استعادة الافتراضي')),
                const Spacer(),
                FilledButton(onPressed: () async {
                  await _saveCategorySettings();
                  if(sheetContext.mounted) Navigator.pop(sheetContext);
                }, child: const Text('حفظ')),
              ])),
            ]),
          ));
        },
      ),
    );
  }

  void _openVoiceAssistant() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CharityVoiceAssistant(
        onNavigate: (destination) {
          go(destination);
          Navigator.of(context).pop();
        },
        onOpenPost: (post) {
          _openNewsPost(post);
          Navigator.of(context).pop();
        },
      ),
    ));
  }

  void _openCart() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() { checkoutUrl = 'https://www.aytamaliraq.com/cart/'; _cartRefreshKey++; });
  }

  void _openQuickDonation() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() {
      page = 3;
      customPage = null;
      wpSelectedCategory = null;
      selectedItem = null;
      checkoutUrl = null;
      _isSlideDestination = false;
      _quickDonationOpen = true;
    });
  }

  void _openQuickDonationCheckout(String url) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' ||
        !['aytamaliraq.com', 'www.aytamaliraq.com'].contains(uri.host.toLowerCase()) ||
        !uri.queryParameters.containsKey('altaawun_qd') ||
        !uri.queryParameters.containsKey('qd_sig')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذر فتح رابط الدفع المعتمد من موقع الجمعية.'),
      ));
      return;
    }
    setState(() {
      checkoutUrl = url;
      _isSlideDestination = false;
      _cartRefreshKey++;
    });
  }

  Widget _quickDonationPage() => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      TextButton.icon(
        onPressed: () => go(3),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى التبرعات والمساهمات'),
      ),
      const SizedBox(height: 8),
      AltaawunQuickDonation(onCheckoutUrl: _openQuickDonationCheckout),
    ],
  );

  void go(int value) => setState(() {
    page = value;
    customPage = null;
    wpSelectedCategory = null;
    selectedItem = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    _quickDonationOpen = false;
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    // Only the homepage header uses the approved horizontal arrangement.
    // All other pages retain their original AppBar and the homepage body is unchanged.
    appBar: page == 0 && customPage == null &&
        wpSelectedCategory == null && selectedItem == null &&
        checkoutUrl == null
      ? PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 96,
              decoration: const BoxDecoration(
                color: Colors.white,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LayoutBuilder(builder: (headerContext, constraints) {
                final compact = constraints.maxWidth < 380;
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(children: [
                    _Emblem(size: compact ? 66 : 76),
                    Container(
                      width: 2,
                      height: compact ? 56 : 65,
                      color: const Color(0xFF075C39),
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    Expanded(child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('جمعية التعاون الخيرية',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 14 : 17,
                              fontWeight: FontWeight.w900,
                              height: 1.3,
                            )),
                          const SizedBox(height: 3),
                          Text('نصنع لهم مستقبلًا أفضل',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 10 : 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            )),
                        ],
                      ),
                    )),
                    IconButton(
                      tooltip: 'الإشعارات',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: _inboxIcon(),
                      onPressed: _showInbox,
                    ),
                    // The custom homepage AppBar must also expose the cart.
                    // Previously only the secondary AppBar had this action.
                    if (defaultTargetPlatform != TargetPlatform.iOS)
                      IconButton(
                        tooltip: 'سلة الكفالات والتبرعات',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40, minHeight: 42),
                        onPressed: _openCart,
                        icon: Badge(
                          isLabelVisible: _cartCount != null && _cartCount! > 0,
                          label: Text((_cartCount ?? 0).toString()),
                          child: const Icon(Icons.volunteer_activism_outlined,
                            color: Color(0xFF075C39)),
                        ),
                      ),
                    Builder(builder: (menuContext) => IconButton(
                      tooltip: 'القائمة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: const Icon(Icons.menu,
                        color: Color(0xFF075C39)),
                      onPressed: () => Scaffold.of(menuContext).openDrawer(),
                    )),
                  ]),
                );
              }),
            ),
          ),
        )
      : AppBar(
      toolbarHeight: page == 0 ? 154 : 86,
      backgroundColor: Colors.white,
      foregroundColor: deepGreen,
      leading: Builder(builder: (context) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer())),
      titleSpacing: 0,
      title: page == 0 ? const Column(mainAxisSize: MainAxisSize.min, children: [
        // Keep emblem at its intended size; shrink text only if necessary.
        _Emblem(size: 86),
        SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, child: Text('جمعية التعاون الخيرية',
          maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
        FittedBox(fit: BoxFit.scaleDown, child: Text('مدرسة الأيتام وكفالتهم',
          maxLines: 1, style: TextStyle(fontSize: 12))),
      ]) : Text(names[page], style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      actions: [if (defaultTargetPlatform != TargetPlatform.iOS) IconButton(
        tooltip: 'سلة الكفالات والتبرعات',
        onPressed: _openCart,
        icon: Badge(
          isLabelVisible: _cartCount != null && _cartCount! > 0,
          label: Text((_cartCount ?? 0).toString()),
          child: const Icon(Icons.volunteer_activism_outlined, color: green),
        ),
      ), if (page == 0) IconButton(
        tooltip: 'الإشعارات',
        onPressed: _showInbox,
        icon: _inboxIcon(),
      )],
    ),
    drawer: Drawer(child: SafeArea(child: Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(24), color: green,
        child: const Column(children: [_Emblem(size: 76), SizedBox(height: 12),
          Text('جمعية التعاون الخيرية', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))])),
      ListTile(
        leading: const Icon(Icons.refresh, color: green),
        title: const Text('تصنيفات التطبيق'),
        subtitle: const Text('تُحدّث تلقائيًا من لوحة إدارة الموقع'),
        onTap: () { Navigator.pop(context); go(0); },
      ),
      if (defaultTargetPlatform != TargetPlatform.iOS) ListTile(leading: const Icon(Icons.volunteer_activism_outlined, color: green),
        title: const Text('سلة الكفالات والتبرعات'),
        onTap: () { Navigator.pop(context); _openCart(); }),
      ListTile(
        leading: const Icon(Icons.settings_outlined, color: green),
        title: const Text('الإعدادات'),
        subtitle: const Text('جميع خيارات التطبيق من صفحة حسابي'),
        onTap: () { Navigator.pop(context); go(7); _openAppSettings(); },
      ),
      Expanded(child: ListView(children: [
        for (var i = 0; i < names.length; i++)
          ListTile(
            leading: Icon(_icons[i], color: green), title: Text(names[i]),
            onTap: () { Navigator.pop(context); go(i); },
          ),
      ])),
    ]))),
    body: Stack(children: [
      IndexedStack(index: checkoutUrl == null ||
          (defaultTargetPlatform == TargetPlatform.iOS && !_isSlideDestination) ? 0 : 1, children: [
      selectedItem != null ? _inAppDetails() : wpSelectedCategory != null ? _wordPressPosts() : _quickDonationOpen ? _quickDonationPage() : customPage != null ? _customSection(customPage!) : page == 0 ? _home() : page == 7 ? _accountPage() : _section(),
      if (defaultTargetPlatform != TargetPlatform.iOS || _isSlideDestination)
          _inAppCheckout() else const SizedBox.shrink(),
      ]),
      // Separate same-origin cart reader: initialise the badge when the app starts,
      // even if the customer has not opened the visible WooCommerce checkout.
      if (defaultTargetPlatform != TargetPlatform.iOS) Offstage(
        offstage: true,
        child: SizedBox(width: 1, height: 1,
          child: _CheckoutContent(
            key: ValueKey('cart-reader-$_cartRefreshKey'),
            url: 'https://www.aytamaliraq.com/cart/',
            onCartCount: (count) {
              if (mounted && _cartCount != count) setState(() => _cartCount = count);
            },
          ),
        ),
      ),
    ]),
    bottomNavigationBar: NavigationBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      height: 72,
      selectedIndex: [0, 3, 4, 1, 7].indexOf(page) < 0 ? 0 : [0, 3, 4, 1, 7].indexOf(page),
      onDestinationSelected: (index) => go([0, 3, 4, 1, 7][index]),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
        NavigationDestination(icon: Icon(Icons.favorite_border), label: 'تبرع'),
        NavigationDestination(icon: Icon(Icons.article_outlined), label: 'الأخبار'),
        NavigationDestination(icon: Icon(Icons.volunteer_activism_outlined), label: 'كفالة'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'حسابي'),
      ],
    ),
  );

  static const _icons = [
    Icons.home, Icons.favorite, Icons.school, Icons.volunteer_activism,
    Icons.article, Icons.photo_library, Icons.menu_book, Icons.person_outline,
  ];

  Widget _customSection(int id) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      TextButton.icon(
        onPressed: () => go(0),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى الرئيسية'),
      ),
      const SizedBox(height: 30),
      const Icon(Icons.folder_open, size: 86, color: green),
      const SizedBox(height: 18),
      Text(_labelFor(id), textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      const Text('هذا التصنيف جاهز للعرض. يمكن ربط محتواه لاحقًا بموقع الجمعية.',
          textAlign: TextAlign.center),
    ],
  );

  IconData _categoryIcon(String name) {
    if (RegExp(r'كفال|يتيم|أيتام|ايتام').hasMatch(name)) return Icons.volunteer_activism_outlined;
    if (RegExp(r'مناشد|إنسان').hasMatch(name)) return Icons.favorite_border;
    if (RegExp(r'غذائ|سلة').hasMatch(name)) return Icons.shopping_basket_outlined;
    if (RegExp(r'مدرس|طالب|تعليم').hasMatch(name)) return Icons.school_outlined;
    if (RegExp(r'تبرع|صدقات').hasMatch(name)) return Icons.favorite_outline;
    return Icons.folder_open;
  }

  Widget _home() => ListView(padding: EdgeInsets.zero, children: [
    const SizedBox(height: 12),
    if (_appSlides.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _remoteSlider()) else Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 240, child: Stack(fit: StackFit.expand, children: [
      Image.asset(
        'assets/home_hero.jpg',
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF194B2F), Color(0xFF00642D)]))),
      ),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.centerLeft, end: Alignment.centerRight,
        colors: [Colors.transparent, Color(0xE8004C29)]))),
      Positioned(top: 28, right: 18, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: const [
          Text('بكفالتك\nنمنحهم\nمستقبلًا أفضل',
            style: TextStyle(fontSize: 29, color: Colors.white, fontWeight: FontWeight.w900, height: 1.3)),
        ],
      )),
      Positioned(bottom: 18, right: 18, child: FilledButton.icon(
        onPressed: () => go(1),
        style: FilledButton.styleFrom(backgroundColor: green, side: const BorderSide(color: Colors.white)),
        icon: const Icon(Icons.favorite_border), label: const Text('كفالة يتيم',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
      )),
    ])))),
    if (defaultTargetPlatform != TargetPlatform.iOS)
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined, size: 25),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Text('تبرع الآن', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ),
    Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      GridView.count(
        shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: _homeTileSize == 'small' ? 3 : (_homeTileSize == 'large' ? 1 : 2),
        mainAxisSpacing: 9, crossAxisSpacing: 9,
        mainAxisExtent: _orderedWpCategories.fold<double>(_homeTileSize == 'small' ? 112 : (_homeTileSize == 'large' ? 190 : 160), (height, category) { final value=_remoteSize(_remoteTile(category)['tile_height'],height,90,260); return value>height?value:height; }),
        children: [
          for (final category in _orderedWpCategories)
            Material(
              color: _tileColor(category),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openWordPressCategory(
                    category['id'] as int, category['name'] as String,
                    category['type'] as String),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _remoteTileIcon(category, _homeTileSize == 'small' ? 26 : (_homeTileSize == 'large' ? 46 : 36)),
                  const SizedBox(height: 7),
                  Flexible(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(category['name'] as String,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: _homeTileSize == 'small' ? 11 : (_homeTileSize == 'large' ? 18 : 14), fontWeight: FontWeight.bold, color: Color(wpCategoryTextColors[_wpKey(category)] ?? 0xFF075C39)))),
                  ),
                ]),
              ),
            ),
        ],
      ),
      if (wpLoading)
        const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())
      else if (wpError != null)
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Text(wpError!, textAlign: TextAlign.center),
          TextButton(onPressed: _loadWordPressCategories, child: const Text('إعادة المحاولة')),
        ]))
      else if (wpCategories.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
          child: Text('لم يتم اختيار تصنيفات للتطبيق من لوحة ووردبريس بعد.',
            textAlign: TextAlign.center)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('أحدث الأخبار', style: TextStyle(color: deepGreen, fontSize: 22, fontWeight: FontWeight.w900)),
        TextButton(onPressed: () => go(4), child: const Text('عرض الكل')),
      ]),
      _newsFeed(homePreview: true),
      Center(child: TextButton.icon(onPressed: () => go(4),
        icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأخبار'))),
    ])),
  ]);

  Widget _shortcut(IconData icon, String title, int destination, {Color color = green}) =>
    Material(color: Colors.white, borderRadius: BorderRadius.circular(14),
      child: InkWell(borderRadius: BorderRadius.circular(14), onTap: () => destination >= 100 ? _openCustomCategory(destination) : go(destination),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(height: 9),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ])));

  Widget _sponsorshipProducts() {
    final categories = wpCategories.where((c) =>
      c['type'] == 'product_cat' &&
      RegExp(r'كفال|يتيم|أيتام|ايتام|orphan|sponsor', caseSensitive: false)
        .hasMatch((c['name'] ?? '').toString())).toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(20),
        child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16),
        child: Text('لا يوجد تصنيف كفالات منشور حاليًا', textAlign: TextAlign.center));
    }
    final category = categories.first;
    final id = category['id'] as int;
    final title = (category['name'] ?? 'اكفل يتيمًا').toString();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('الأيتام المتاحون للكفالة',
        style: TextStyle(fontSize: 21, color: deepGreen, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      FutureBuilder<http.Response>(
        future: http.get(Uri.parse('$_site/wp-json/altaawun/v1/products?category=$id'))
          .timeout(const Duration(seconds: 15)),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: Padding(padding: EdgeInsets.all(20),
              child: CircularProgressIndicator()));
          }
          if (snapshot.hasError || snapshot.data?.statusCode != 200) {
            return const Text('تعذر تحميل الأيتام، تحقق من اتصال الإنترنت');
          }
          try {
            final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
            final products = (decoded['products'] as List).whereType<Map>().take(10).toList();
            if (products.isEmpty) return const Text('لا توجد كفالات منشورة حاليًا');
            return Column(children: [
              for (final product in products) Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(padding: const EdgeInsets.all(12), child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text((product['name'] ?? '').toString(), textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (defaultTargetPlatform != TargetPlatform.iOS)
                         Text(_plainText((product['price'] ?? '').toString()),
                           style: const TextStyle(fontSize: 15, color: green)),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () => setState(() {
                          wpSelectedType = 'product_cat';
                          wpSelectedCategory = id;
                          wpSelectedTitle = title;
                          selectedItem = Map<String, dynamic>.from(product);
                          checkoutUrl = null;
                        }),
                        child: Text(defaultTargetPlatform == TargetPlatform.iOS ? 'عرض التفاصيل' : 'اكفل الآن')),
                    ])),
                    const SizedBox(width: 12),
                    ClipRRect(borderRadius: BorderRadius.circular(9),
                      child: (product['image'] ?? '').toString().isNotEmpty
                        ? Image.network((product['image'] ?? '').toString(), width: 100, height: 112,
                            fit: BoxFit.cover, errorBuilder: (_, __, ___) =>
                              const SizedBox(width: 100, child: Icon(Icons.person_outline)))
                        : const SizedBox(width: 100, height: 112,
                            child: Icon(Icons.person_outline, color: green, size: 44))),
                  ]),
                )),
              TextButton.icon(
                onPressed: () => _openWordPressCategory(id, title, 'product_cat'),
                icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأيتام')),
            ]);
          } catch (_) {
            return const Text('تعذر قراءة بيانات الكفالات');
          }
        },
      ),
    ]);
  }

  Widget _donationCategories() {
    final categories = wpCategories.where((c) => c['type'] == 'product_cat').toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return Column(children: [
        const Text('لا توجد حالات تبرع أو كفالة منشورة حاليًا.'),
        TextButton.icon(onPressed: () => _loadWordPressCategories(),
          icon: const Icon(Icons.refresh), label: const Text('تحديث الحالات')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('حالات التبرع والكفالة', style: TextStyle(
        fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      for (final category in categories) Card(
        child: ListTile(
          leading: const Icon(Icons.volunteer_activism, color: green),
          title: Text((category['name'] ?? '').toString()),
          subtitle: const Text('عرض الحالات والتفاصيل'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _openWordPressCategory(
            category['id'] as int, (category['name'] ?? '').toString(), 'product_cat'),
        ),
      ),
      const Padding(padding: EdgeInsets.all(8),
        child: Text('يتم إتمام أي تبرع متاح عبر موقع الجمعية داخل التطبيق، ولا يجمع التطبيق بيانات الدفع مباشرة.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
    ]);
  }

  Future<List<Map<String, dynamic>>>? _newsCache;
  Future<List<Map<String, dynamic>>> _fetchNews() async {
    final uri = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/posts?_embed=1&per_page=50&orderby=date&order=desc');
    final response = await http.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw Exception('تعذر تحميل الأخبار');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) throw Exception('استجابة غير متوقعة');
    return data.whereType<Map<String, dynamic>>().toList();
  }

  void _refreshNews() => setState(() { _newsCache = _fetchNews(); });

  void _openNewsPost(Map<String, dynamic> post) => setState(() {
    page = 4;
    wpSelectedType = 'category';
    wpSelectedCategory = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    selectedItem = Map<String, dynamic>.from(post);
  });

  Widget _newsFeed({bool homePreview = false}) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _newsCache ??= _fetchNews(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Column(children: [
          const Text('تعذر تحميل الأخبار. تحقق من الإنترنت وحاول مجددًا.'),
          TextButton.icon(onPressed: _refreshNews, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
        ]);
      }
      final allPosts = snapshot.data ?? [];
      final posts = homePreview ? allPosts.take(10).toList() : allPosts.take(50).toList();
      if (posts.isEmpty) return const Center(child: Text('لا توجد أخبار منشورة حاليًا'));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!homePreview) Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('آخر ' + posts.length.toString() + ' خبر', textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: deepGreen))),
        for (final post in posts) Column(children: [
          InkWell(
            onTap: () => _openNewsPost(post),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_plainText((post['title']?['rendered'] ?? '').toString()),
                    textAlign: TextAlign.right, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.35)),
                  const SizedBox(height: 7),
                  Text((post['date'] ?? '').toString().split('T').first,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ])),
                const SizedBox(width: 12),
                ClipRRect(borderRadius: BorderRadius.circular(10), child:
                  _postImage(post).isNotEmpty
                    ? Image.network(_postImage(post), width: 92, height: 86, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(width: 92, height: 86,
                          child: Icon(Icons.article_outlined, color: green)))
                    : const SizedBox(width: 92, height: 86,
                        child: Icon(Icons.article_outlined, color: green, size: 35))),
              ]),
            ),
          ),
          const Divider(height: 1),
        ]),
      ]);
    },
  );

  void _openAppSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (settingsContext) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('الإعدادات'),
          backgroundColor: Colors.white,
          foregroundColor: deepGreen,
        ),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('إعدادات التطبيق', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: deepGreen)),
          ),
          ListTile(
            leading: const Icon(Icons.record_voice_over, color: green),
            title: const Text('المساعد الصوتي'),
            subtitle: const Text('التحدث والقراءة والاستماع المستمر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _openVoiceAssistant,
          ),
          ListTile(
            leading: const Icon(Icons.text_fields, color: green),
            title: const Text('الخط وحجم الكتابة'),
            subtitle: const Text('Cairo والخطوط الأخرى'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showFontPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active, color: green),
            title: const Text('الإشعارات والأصوات'),
            subtitle: const Text('النغمات والاهتزاز'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showNotificationPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.refresh, color: green),
            title: const Text('إعادة تسجيل إشعارات الآيفون'),
            subtitle: Text(_pushDiagnostic),
            trailing: const Icon(Icons.chevron_left),
            onTap: _setupPush,
          ),
          ListTile(
            leading: const Icon(Icons.copy_all_outlined, color: green),
            title: const Text('نسخ رمز اختبار الإشعارات (FCM)'),
            subtitle: const Text('لإرسال إشعار تجريبي لهذا الجهاز من Firebase'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              try {
                String? token = _fcmToken;
                if (token == null || token.isEmpty) {
                  if (defaultTargetPlatform == TargetPlatform.iOS) {
                    final apns = await FirebaseMessaging.instance.getAPNSToken();
                    if (apns == null) {
                      if (settingsContext.mounted) {
                        ScaffoldMessenger.of(settingsContext).showSnackBar(
                          const SnackBar(content: Text('رمز APNs غير جاهز. افتح التطبيق وانتظر قليلًا ثم حاول مجددًا.')),
                        );
                      }
                      return;
                    }
                  }
                  token = await FirebaseMessaging.instance.getToken();
                }
                if (token == null || token.isEmpty) {
                  throw StateError('FCM token unavailable');
                }
                await Clipboard.setData(ClipboardData(text: token));
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    const SnackBar(content: Text('تم نسخ رمز FCM. الصقه في Firebase > Test on device. لا تشاركه علنًا.')),
                  );
                }
              } catch (error) {
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    SnackBar(content: Text('تعذر الحصول على رمز FCM: $error')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.dashboard_customize, color: green),
            title: const Text('تخصيص الصفحة الرئيسية'),
            subtitle: const Text('ترتيب الأقسام وحجم المربعات وإخفاؤها'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _manageCategories,
          ),
          ListTile(
            leading: const Icon(Icons.system_update_alt, color: green),
            title: const Text('التحقق من تحديث التطبيق'),
            subtitle: const Text('البحث عن أحدث إصدار متاح في المتجر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => AppUpdateService.checkForUpdates(settingsContext, manual: true),
          ),
          const Divider(),
          FutureBuilder(
            future: AppUpdateService.installedVersion(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              final version = info == null ? '—' : info.version;
              final build = info == null ? '—' : info.buildNumber;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(children: [
                  Text('الإصدار: $version   |   رقم البناء: $build',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54)),
                  const SizedBox(height: 6),
                  const Text('By Saheb Altaai',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: green, fontWeight: FontWeight.w600)),
                ]),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('يمكن تغيير هذه الخيارات في أي وقت.', style: TextStyle(color: Colors.black54)),
          ),
        ]),
      ),
    ));
  }

  Widget _accountPage() => CharityAccountPage(cartCount: _cartCount, onOpenCart: _openCart);

  Widget _section() {
    final descriptions = [
      '',
      'كن سببًا في سعادة يتيم. الكفالة ليست مالًا فقط، بل هي رعاية واهتمام ومستقبل مشرق.',
      'نوفر لأبنائنا بيئة تعليمية آمنة ومتكاملة لبناء مستقبلهم.',
      'ساهم في دعم برامج الجمعية عبر وسائل تبرع موثوقة.',
      'تابع آخر الأخبار والأنشطة والمبادرات.',
      'صور وفيديوهات أنشطة المدرسة والجمعية.',
      'جمعية التعاون الخيرية — مدرسة الأيتام وكفالتهم.',
    ];
    return ListView(padding: const EdgeInsets.all(18), children: [
      Container(
        height: 180,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [deepGreen, green]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(child: Icon(_icons[page], size: 85, color: Colors.white)),
      ),
      const SizedBox(height: 18),
      Text(names[page], textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, color: deepGreen, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      Text(descriptions[page], textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.7)),
      const SizedBox(height: 18),
      if (page == 1) ...[
        _feature(Icons.description_outlined, 'تقرير دوري عن حالة اليتيم'),
        _feature(Icons.auto_stories_outlined, 'متابعة تطوره الدراسي'),
        _feature(Icons.shield_outlined, 'خصوصية وأمان بيانات الأطفال'),
        const SizedBox(height: 8),
        _sponsorshipProducts(),
      ] else if (page == 2) ...[
        _feature(Icons.menu_book, 'مناهج دراسية'),
        _feature(Icons.groups, 'أنشطة طلابية'),
        _feature(Icons.school, 'المرافق والمدرسون'),
        _feature(Icons.photo_library, 'الصور والفيديوهات'),
      ] else if (page == 3) ...[
        if (defaultTargetPlatform == TargetPlatform.iOS) ...[
          const _IosDonationInformation(),
        ] else ...[
          FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined),
            label: const Text('تبرع الآن — التبرع السريع'),
          ),
          const SizedBox(height: 16),
          _donationCategories(),
        ],
      ] else if (page == 4) ...[
        _newsFeed(),
      ] else if (page == 6) ...[
        const CharityAboutContent(),
      ] else ...[
        _feature(Icons.info_outline, 'سيظهر المحتوى المعتمد بعد ربط لوحة إدارة الجمعية'),
      ],
    ]);
  }

  Widget _feature(IconData icon, String text) => Card(
    child: ListTile(leading: Icon(icon, color: green), title: Text(text)),
  );
  Widget _disabledAction(String text) => FilledButton(
    onPressed: null, child: Padding(padding: const EdgeInsets.all(10), child: Text(text)),
  );
}

// Informational-only donation section for iOS until the charity's payment
// gateway is configured and the external Safari checkout is verified.
class _IosDonationInformation extends StatelessWidget {
  const _IosDonationInformation();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('برامج التبرعات والمساهمات',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      SizedBox(height: 16),
      Text('تعمل جمعية التعاون الخيرية على دعم الأيتام والتعليم والمبادرات الإنسانية.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.7)),
      SizedBox(height: 12),
      Text('خدمة التبرع الإلكتروني غير متاحة حاليًا عبر تطبيق iPhone. يمكن متابعة أخبار الجمعية وأنشطتها من الأقسام الأخرى.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.7)),
    ],
  );
}

class _CategoryAddField extends StatefulWidget {
  final ValueChanged<String> onAdd;
  const _CategoryAddField({required this.onAdd});

  @override
  State<_CategoryAddField> createState() => _CategoryAddFieldState();
}

class _CategoryAddFieldState extends State<_CategoryAddField> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    widget.onAdd(name);
    _controller.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: TextField(
      controller: _controller,
      maxLength: 50,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(
        labelText: 'اسم التصنيف الجديد',
        hintText: 'مثال: مشاريع الجمعية',
        counterText: '',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    )),
    const SizedBox(width: 8),
    FilledButton.icon(
      onPressed: _submit,
      icon: const Icon(Icons.add),
      label: const Text('إضافة'),
    ),
  ]);
}).hasMatch(value)) return value;
  if (RegExp(r'^07\d{9}
  final String content;
  final ValueChanged<String> onLink;
  const _HtmlContent({required this.content, required this.onLink});
  @override
  State<_HtmlContent> createState() => _HtmlContentState();
}
class _HtmlContentState extends State<_HtmlContent> {
  late final WebViewController controller;
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri != null && uri.scheme == 'https' && request.isMainFrame) {
            widget.onLink(request.url);
          }
          return NavigationDecision.prevent;
        },
      ));
    controller.loadHtmlString(
      '<!doctype html><html lang="ar" dir="rtl"><head>'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>body{font-family:sans-serif;font-size:17px;line-height:1.8;'
      'padding:8px;margin:0;overflow-wrap:anywhere;}'
      'img,video,audio,iframe,embed{max-width:100%;}'
      'img{height:auto;}video{height:auto;}audio{width:100%;}'
      'iframe{width:100%;min-height:260px;border:0;}</style></head><body>'
      '${widget.content}'
      '<script>document.querySelectorAll("video,audio").forEach(function(m){'
      'm.setAttribute("controls","controls");m.setAttribute("preload","metadata");'
      '});</script></body></html>',
      baseUrl: 'https://www.aytamaliraq.com/',
    );
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}
class _CheckoutContent extends StatefulWidget {
  final String url;
  final ValueChanged<int> onCartCount;
  final bool allowSiteNavigation;
  final VoidCallback? onPageNotFound;
  const _CheckoutContent({super.key, required this.url, required this.onCartCount, this.allowSiteNavigation = false, this.onPageNotFound});
  @override
  State<_CheckoutContent> createState() => _CheckoutContentState();
}
class _CheckoutContentState extends State<_CheckoutContent> {
  late final WebViewController controller;
  bool _errorReported = false;
  static const _authStorage = FlutterSecureStorage();
  Future<void> _loadCheckoutWithAccount(String destination) async {
    final target = Uri.tryParse(destination);
    if (widget.allowSiteNavigation || target == null || target.scheme != 'https' ||
        !const ['www.aytamaliraq.com', 'aytamaliraq.com'].contains(target.host) ||
        !(target.path.contains('/cart') || target.path.contains('/checkout') ||
          target.queryParameters.containsKey('altaawun_qd'))) {
      await controller.loadRequest(Uri.parse(destination));
      return;
    }
    try {
      final token = await _authStorage.read(key: 'altaawun_token');
      if (token != null && token.isNotEmpty) {
        final response = await http.post(
          Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-app/v1/cart-session'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json', 'Content-Type': 'application/json'},
          body: jsonEncode({'destination': destination}),
        ).timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final payload = jsonDecode(response.body);
          final bridgeUrl = Uri.tryParse((payload['url'] ?? '').toString());
          if (bridgeUrl != null && bridgeUrl.scheme == 'https' &&
              (bridgeUrl.host == 'www.aytamaliraq.com' || bridgeUrl.host == 'aytamaliraq.com')) {
            await controller.loadRequest(bridgeUrl);
            return;
          }
        }
      }
    } catch (_) {
      // Guest checkout remains available when the account bridge is offline.
    }
    await controller.loadRequest(Uri.parse(destination));
  }
  void _reportPageError() {
    if (_errorReported || !widget.allowSiteNavigation) return;
    _errorReported = true;
    widget.onPageNotFound?.call();
  }
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('AltaawunCart', onMessageReceived: (message) {
        final count = int.tryParse(message.message);
        if (count != null && count >= 0 && mounted) widget.onCartCount(count);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (uri == null || uri.scheme != 'https') return NavigationDecision.prevent;
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final initial = Uri.tryParse(widget.url);
          if (initial == null) return NavigationDecision.prevent;
          final host = uri.host.toLowerCase();
          final sameSite = host == 'aytamaliraq.com' || host == 'www.aytamaliraq.com';
          if (!sameSite) {
            // External payment providers may be needed after the user begins checkout.
            final current = await controller.currentUrl();
            final currentPath = Uri.tryParse(current ?? '')?.path.toLowerCase() ?? '';
            final currentUri = Uri.tryParse(current ?? '');
            final isZainCash = host == 'pg-api.zaincash.iq' || host == 'pg-api-uat.zaincash.iq';
            final fromZainCash = currentUri != null &&
                const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(currentUri.host);
            final fromCheckout = currentUri != null &&
                const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
                (currentPath.contains('/checkout') || currentPath.contains('/order-pay'));
            if (isZainCash && (fromCheckout || fromZainCash)) return NavigationDecision.navigate;
            return currentPath.contains('/checkout') || currentPath.contains('/order-pay')
                ? NavigationDecision.navigate : NavigationDecision.prevent;
          }
          final path = uri.path.toLowerCase();
          if (widget.allowSiteNavigation) return NavigationDecision.navigate;
          final originalPath = initial.path.toLowerCase();
          final isOriginal = path == originalPath;
          final isCheckout = path.contains('/checkout') || path.contains('/cart') ||
              path.contains('/order-pay') || path.contains('/order-received') ||
              path.contains('/my-account') || path.contains('/wc-api/');
          final isZainReturn = path == '/wp-json/altaawun-zaincash/v1/redirect' ||
              path == '/wp-json/altaawun-zaincash/v1/redirect/';
          final isAction = isZainReturn ||
              (path == '/' && uri.queryParameters.containsKey('azc_return') && uri.queryParameters.containsKey('azc_key')) ||
              (path == '/' && const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(Uri.tryParse(await controller.currentUrl() ?? '')?.host)) ||
              (uri.queryParameters.containsKey('altaawun_qd') && uri.queryParameters.containsKey('qd_sig')) ||
              uri.queryParameters.containsKey('altaawun_cart_bridge') ||
              uri.queryParameters.containsKey('add-to-cart') ||
              uri.queryParameters.containsKey('wc-ajax') ||
              uri.queryParameters.containsKey('remove_item') ||
              uri.queryParameters.containsKey('undo_item');
          final currentUri = Uri.tryParse(await controller.currentUrl() ?? '');
          final isReturnHome = path == '/' && currentUri != null &&
              const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
              (currentUri.path.startsWith('/wp-json/altaawun-zaincash/v1/redirect') || currentUri.queryParameters.containsKey('azc_return'));
          return isOriginal || isCheckout || isAction || isReturnHome
              ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _reportPageError();
        },
        onHttpError: (error) {
          if (error.response?.statusCode == 404 || error.response?.statusCode == 410) {
            _reportPageError();
          }
        },
        onPageFinished: (url) {
          final uri = Uri.tryParse(url);
          if (uri != null && (uri.host == 'www.aytamaliraq.com' || uri.host == 'aytamaliraq.com')) {
            if (widget.allowSiteNavigation) {
              controller.runJavaScript(_slideDetailDisplayScript);
            } else {
              controller.runJavaScript(_cartWatcherScript);
              controller.runJavaScript(_appCheckoutDisplayScript);
            }
          }
        },
      ))
      ;
    _loadCheckoutWithAccount(widget.url);
  }
  // Remove unrelated site chrome only while the embedded cart/checkout is open.
  // Keep WooCommerce forms, payment gateways, and order details untouched.
  static const _slideDetailDisplayScript = r'''(function(){
    if(document.getElementById('altaawun-slide-detail-style')) return;
    var style=document.createElement('style');
    style.id='altaawun-slide-detail-style';
    style.textContent=[
      'header, footer, nav, aside, #masthead, #colophon, #secondary,',
      '.site-header, .site-footer, .elementor-location-header, .elementor-location-footer,',
      '.main-navigation, .sidebar, .widget-area, .breadcrumbs, .breadcrumb,',
      '.related-posts, .related, .comments-area, #comments, .social-share,',
      '.share-buttons, .footer-widgets, .footer-bottom, .scroll-to-top,',
      '.back-to-top, .site-info {display:none!important;}',
      'body {margin:0!important;padding:0!important;overflow-x:hidden!important;}',
      'main, article, .entry-content, .site-content, .content-area,',
      '.elementor-location-single {max-width:100%!important;width:100%!important;}',
      'img, video, iframe {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _appCheckoutDisplayScript = r'''(function(){
    var path = location.pathname.toLowerCase();
    if (!(path.includes('/cart') || path.includes('/checkout') || path.includes('/order-pay'))) return;
    if (document.getElementById('altaawun-app-checkout-style')) return;
    var style = document.createElement('style');
    style.id = 'altaawun-app-checkout-style';
    style.textContent = [
      'header.site-header, #masthead, .site-header, .elementor-location-header,',
      'footer, footer.site-footer, #colophon, .site-footer, .elementor-location-footer,',
      '#footer, .footer, .footer-area, .footer-main, .footer-bottom, .site-footer-wrap,',
      '.elementor-widget-social-icons, .social-icons, .footer-social,',
      '.site-info, .footer-widgets, .ast-footer-wrap, .site-below-footer-wrap,',
      '.sidebar, #secondary, .widget-area, .related.products, .up-sells,',
      '.woocommerce-breadcrumb, .scroll-to-top, .back-to-top {display:none!important;}',
      'body {overflow-x:hidden!important;}',
      '.site-content, .content-area, main, .woocommerce {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _cartWatcherScript = r'''(function(){
  if(window.__altaawunCartInstalled) return;
  window.__altaawunCartInstalled = true;
  var last = -1, pending;
  function parse(doc){
    var fields = Array.from(doc.querySelectorAll(
      '.woocommerce-cart-form input.qty, .wc-block-cart-items input.wc-block-components-quantity-selector__input, .wc-block-cart-items input[type="number"]'));
    if(fields.length) return fields.reduce(function(sum,el){return sum+(parseInt(el.value,10)||0);},0);
    var empty = doc.querySelector('.cart-empty, .wc-block-cart__empty-cart__title, .wc-block-cart__empty-cart');
    if(empty) return 0;
    var rows = doc.querySelectorAll('.woocommerce-cart-form .cart_item, .wc-block-cart-items__row');
    if(rows.length) return rows.length;
    return null;
  }
  function report(n){
    if(n !== null && n >= 0 && n !== last && window.AltaawunCart){
      last=n; window.AltaawunCart.postMessage(String(n));
    }
  }
  function refresh(){
    clearTimeout(pending);
    pending=setTimeout(function(){
      var current = parse(document);
      if(/\/cart\/?($|[?#])/.test(location.pathname) && current !== null){report(current);return;}
      fetch('/cart/?altaawun_cart_count=1',{credentials:'same-origin',cache:'no-store'})
        .then(function(r){if(!r.ok)throw Error('cart');return r.text();})
        .then(function(html){report(parse(new DOMParser().parseFromString(html,'text/html')));})
        .catch(function(){});
    },600);
  }
  refresh();
  if(window.jQuery){
    window.jQuery(document.body).on('added_to_cart removed_from_cart wc_fragments_refreshed updated_wc_div updated_cart_totals',refresh);
  }
  document.addEventListener('change',function(e){if(e.target.matches('input.qty'))refresh();});
  new MutationObserver(function(m){
    if(m.some(function(x){return x.addedNodes.length || x.removedNodes.length;}))refresh();
  }).observe(document.body,{childList:true,subtree:true});
})();''';
  @override
  void didUpdateWidget(covariant _CheckoutContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _loadCheckoutWithAccount(widget.url);
    }
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _autoEnterTimer;
  bool _entering = false;
  SplashRemoteConfig _splashConfig = const SplashRemoteConfig();
  File? _cachedSplashImage;
  late final DateTime _splashStartedAt;

  @override
  void initState() {
    super.initState();
    _splashStartedAt = DateTime.now();
    // Start immediately with the safe bundled artwork. WordPress changes
    // update the splash screen on next launch (or this launch if fetched fast).
    _rescheduleAutoEnter(_splashConfig.durationMs);
    unawaited(_loadSplashVisualSettings());
  }

  void _rescheduleAutoEnter(int requestedDurationMs) {
    if (!mounted || _entering) return;
    _autoEnterTimer?.cancel();
    final elapsed = DateTime.now().difference(_splashStartedAt).inMilliseconds;
    final remaining = (requestedDurationMs - elapsed).clamp(100, 8000).toInt();
    _autoEnterTimer = Timer(Duration(milliseconds: remaining), _enterApp);
  }

  Future<void> _loadSplashVisualSettings() async {
    try {
      final cached = await SplashRemoteConfig.cached();
      final savedImage = await SplashRemoteConfig.cachedImage();
      if (cached != null && mounted && !_entering) {
        setState(() {
          _splashConfig = cached;
          _cachedSplashImage = savedImage;
        });
        _rescheduleAutoEnter(cached.durationMs);
      }
    } catch (error) {
      debugPrint('Splash cached settings unavailable: $error');
    }
    try {
      // Public read-only configuration, not an authenticated account page.
      // A short timeout means offline users can still enter quickly.
      final fresh = await SplashRemoteConfig.refresh();
      if (fresh != null) {
        final savedImage = await SplashRemoteConfig.cachedImage();
        if (mounted && !_entering) {
          setState(() {
            _splashConfig = fresh;
            _cachedSplashImage = savedImage;
          });
          _rescheduleAutoEnter(fresh.durationMs);
        }
      }
    } catch (error) {
      debugPrint('Splash WordPress settings unavailable: $error');
    }
  }

  Widget _bundledSplash({BoxFit? fit}) => Image.asset(
    'assets/altaawn_school_splash_approved.jpg',
    fit: fit ?? _splashConfig.fit,
    alignment: _splashConfig.alignment,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );

  Widget _currentSplashImage({BoxFit? fit}) {
    final file = _cachedSplashImage;
    if (_splashConfig.imageUrl.isEmpty || file == null) {
      return _bundledSplash(fit: fit);
    }
    // The approved WordPress image lives on the phone. It still appears
    // immediately when the site is down, even after a device restart.
    return Image.file(
      file,
      fit: fit ?? _splashConfig.fit,
      alignment: _splashConfig.alignment,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => _bundledSplash(),
    );
  }

  void _enterApp() {
    if (!mounted || _entering) return;
    _entering = true;
    _autoEnterTimer?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const CharityShell()),
    );
  }

  @override
  void dispose() {
    _autoEnterTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
    child: Scaffold(
      body: LayoutBuilder(builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          // Draw the artwork edge-to-edge. Avoid a second colored startup
          // panel or a safe-area strip above the approved school poster.
          const ColoredBox(color: Colors.white),
          Positioned.fill(
            child: _currentSplashImage(fit: BoxFit.fill),
          ),
        ],
      )),
    ),
  );
}

class _SchoolIllustration extends StatelessWidget {
  const _SchoolIllustration();
  @override
  Widget build(BuildContext context) => Stack(children: [
    Positioned.fill(child: CustomPaint(painter: _SchoolPainter())),
    const Positioned(left: 15, bottom: 22,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 86)),
    const Positioned(right: 8, bottom: 20,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 96)),
    const Positioned(left: 55, right: 55, bottom: 8,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 48),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 52),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 46),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 50),
      ])),
  ]);
}

class _SchoolPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final wall = Paint()..color = const Color(0xFFF0D7AE);
    final outline = Paint()..color = const Color(0xFFCAAC81);
    canvas.drawRect(Rect.fromLTWH(w * .10, h * .20, w * .80, h * .52), wall);
    canvas.drawRect(Rect.fromLTWH(w * .28, h * .11, w * .44, h * .61), wall);
    canvas.drawRect(Rect.fromLTWH(w * .26, h * .10, w * .48, h * .035), outline);
    for (var i = 0; i < 7; i++) {
      final x = w * (.16 + i * .115);
      canvas.drawRect(Rect.fromLTWH(x, h * .33, w * .062, h * .13),
        Paint()..color = const Color(0xFF74B5D0));
    }
    canvas.drawRect(Rect.fromLTWH(w * .44, h * .43, w * .12, h * .29),
      Paint()..color = const Color(0xFF5E8B96));
    canvas.drawRect(Rect.fromLTWH(w * .47, h * .17, w * .06, h * .09),
      Paint()..color = red);
    canvas.drawRect(Rect.fromLTWH(w * .08, h * .71, w * .84, h * .025),
      Paint()..color = const Color(0xFFB9C49C));
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Emblem extends StatelessWidget {
  final double size;
  const _Emblem({this.size = 48});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Image.asset(
      'assets/png_style_emblem_the_same_arabic_logo_arched_em.png',
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.volunteer_activism, size: size * .7, color: red),
    ),
  );
}

class CharityShell extends StatefulWidget {
  const CharityShell({super.key});
  @override
  State<CharityShell> createState() => _CharityShellState();
}

class _CharityShellState extends State<CharityShell> with WidgetsBindingObserver {
  List<Map<String, dynamic>> _appSlides = [];
  int _slideIndex = 0;
  int _slideSeconds = 5;
  bool _slideAutoplay = true;
  Timer? _slideTimer;

  Future<void> _loadAppSlides() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/slides')).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final slides = (data['slides'] as List? ?? []).whereType<Map<String, dynamic>>().where((e) => (e['image'] ?? '').toString().startsWith('https://')).toList();
      if (!mounted) return;
      setState(() {
        _appSlides = slides;
        _slideIndex = 0;
        _slideSeconds = ((data['interval'] as num?)?.toInt() ?? 5).clamp(2, 30);
        _slideAutoplay = data['autoplay'] != false;
      });
      _restartSlideTimer();
    } catch (_) { /* Retain the existing offline banner. */ }
  }

  void _restartSlideTimer() {
    _slideTimer?.cancel();
    if (_appSlides.length < 2 || !_slideAutoplay) return;
    _slideTimer = Timer.periodic(Duration(seconds: _slideSeconds), (_) {
      if (mounted && page == 0) setState(() => _slideIndex = (_slideIndex + 1) % _appSlides.length);
    });
  }

  void _advanceSlide(int direction) {
    if (_appSlides.isEmpty) return;
    setState(() => _slideIndex = (_slideIndex + direction + _appSlides.length) % _appSlides.length);
    _restartSlideTimer();
  }

  Widget _remoteSlider() {
    final slide = _appSlides[_slideIndex];
    final url = (slide['url'] ?? '').toString();
    return Column(children: [
      SizedBox(height: 240, child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(fit: StackFit.expand, children: [
          Image.network(slide['image'].toString(), fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFE7F2EA))),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [Colors.transparent, Color(0xD9004C29)]))),
          Positioned(right: 20, top: 24, left: 80, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((slide['title'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
              Text((slide['subtitle'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 16)),
            ])),
          if (url.startsWith('https://')) Positioned(right: 18, bottom: 16,
            child: FilledButton(onPressed: () => _openSlideUrl(url),
              child: Text((slide['button'] ?? 'المزيد').toString()))),
          if (_appSlides.length > 1) ...[
            Positioned(left: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(-1), icon: const Icon(Icons.chevron_left))),
            Positioned(right: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(1), icon: const Icon(Icons.chevron_right))),
          ],
        ]),
      )),
      if (_appSlides.length > 1) Padding(padding: const EdgeInsets.only(top: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < _appSlides.length; i++)
            Container(margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _slideIndex ? 20 : 7,
              height: 7, decoration: BoxDecoration(color: i == _slideIndex ? green : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(8))),
        ])),
    ]);
  }

  int? _cartCount;
  int _cartRefreshKey = 0;
  String? _fcmToken;
  String _notificationTone = 'managed';
  Map<String, String> _managedTones = {'urgent': 'tone1', 'normal': 'tone10'};
  Future<void> _refreshManagedTones() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/tone-settings')).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      for (final kind in ['urgent', 'normal']) {
        final value = data[kind]?.toString() ?? '';
        if (const ['tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(value)) {
          _managedTones[kind] = value;
        }
      }
    } catch (e) { debugPrint('Managed tones: $e'); }
  }
  bool _notificationVibration = true;
  String _homeTileSize = 'medium';

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    // iOS notifications use APNs foreground presentation.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (_notificationTone == 'managed') await _refreshManagedTones();
    final tone = _notificationTone == 'managed' ? (_managedTones[message.data['type'] == 'urgent' ? 'urgent' : 'normal'] ?? 'default') : _notificationTone;
    final channelId = _notificationChannelPrefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    await _localNotifications.show(
      message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      message.notification?.title ?? 'جمعية التعاون الخيرية',
      message.notification?.body ?? 'لديك إشعار جديد',
      NotificationDetails(android: AndroidNotificationDetails(
        channelId, 'إشعارات الجمعية',
        importance: Importance.high, priority: Priority.high,
        playSound: true,
        sound: tone == 'default' ? null : RawResourceAndroidNotificationSound('altaawun_' + tone),
        enableVibration: _notificationVibration,
      )),
      payload: _notificationDestination(message.data) ??
          (message.data['screen'] == 'message'
            ? 'altaawun_message:${jsonEncode({
                'title': message.data['title'] ?? message.notification?.title ?? '',
                'body': message.data['body'] ?? message.notification?.body ?? '',
              })}'
            : ''),
    );
  }

  Future<void> _syncNotificationToneTopic() async {
    final tone = _notificationTone;
    final prefix = Platform.isAndroid ? 'altaawun_android_tone_' : 'altaawun_tone_';
    final desired = prefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    final messaging = FirebaseMessaging.instance;
    // Remove legacy broadcasts to prevent duplicate notifications.
    await messaging.subscribeToTopic(desired);
    for (final candidate in const ['urgent', 'news', 'soft', 'default', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15', 'managed']) {
      for (final mode in const ['_vibrate', '_silent']) {
        final topic = prefix + candidate + mode;
        if (topic != desired) await messaging.unsubscribeFromTopic(topic);
        if (Platform.isAndroid) {
          await messaging.unsubscribeFromTopic('altaawun_tone_' + candidate + mode);
        }
      }
    }
    await messaging.unsubscribeFromTopic('altaawun_updates');
  }

  Future<void> _restorePushPreferencesAndRegister() async {
    try {
      await _loadNotificationPreferences();
    } catch (error) {
      debugPrint('Push preferences load failed: $error');
    }
    if (mounted) await _setupPush();
  }

  Future<void> _loadNotificationPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      final saved = prefs.getString('notification_tone');
      _notificationTone = const ['managed', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(saved) ? saved! : 'managed';
      _notificationVibration = prefs.getBool('notification_vibration') ?? true;
    });
  }

  Future<void> _showFontPreferences() async {
    String font = selectedAppFont.value;
    String size = selectedAppFontSize.value;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('نوع الخط وحجمه'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final option in const ['Tajawal', 'Cairo', 'Almarai', 'Amiri'])
                RadioListTile<String>(
                  title: Text(option),
                  value: option,
                  groupValue: font,
                  onChanged: (value) => refresh(() => font = value ?? 'Tajawal'),
                ),
              const Divider(),
              const Text('حجم الخط'),
              for (final option in const [('small', 'صغير'), ('medium', 'متوسط'), ('large', 'كبير')])
                RadioListTile<String>(
                  title: Text(option.$2),
                  value: option.$1,
                  groupValue: size,
                  onChanged: (value) => refresh(() => size = value ?? 'medium'),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString('app_font', font);
                await prefs.setString('app_font_size', size);
                selectedAppFont.value = font;
                selectedAppFontSize.value = size;
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNotificationPreferences() async {
    await _refreshManagedTones();
    if (!mounted) return;
    String selected = _notificationTone;
    bool vibration = _notificationVibration;
    final preview = AudioPlayer();
    String? playing;
    try {
      await showDialog<void>(context: context, builder: (dialogContext) =>
        StatefulBuilder(builder: (context, update) => AlertDialog(
          title: const Text('إعدادات الإشعارات'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('استمع إلى النغمة قبل اختيارها وحفظها.'),
            for (final option in const [
              ('managed', 'إعدادات ووردبريس تلقائيًا'),
              ('tone1', '1 — عاجل'),
              ('tone10', '10 — رنين ناعم'),
              ('tone11', '11 — ثلاث نغمات'),
              ('tone12', '12 — رنين زجاجي'),
              ('tone13', '13 — أجراس هادئة'),
              ('tone14', '14 — نغمة إلكترونية'),
              ('tone15', '15 — إشعار راقٍ'),
            ]) Row(children: [
              Expanded(child: RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                title: Text(option.$2, style: const TextStyle(fontSize: 13)),
                value: option.$1, groupValue: selected,
                onChanged: (value) => update(() => selected = value ?? 'managed'),
              )),
              IconButton(
                tooltip: 'استماع',
                icon: const Icon(Icons.play_circle_outline),
                onPressed: () async {
                  await preview.stop();
                  final id = option.$1 == 'managed' ? (_managedTones['normal'] ?? 'tone10') : option.$1;
                  await preview.play(AssetSource('tones/$id.wav'));
                  update(() => playing = option.$1);
                },
              ),
              IconButton(
                tooltip: 'إيقاف',
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: playing == option.$1 ? () async {
                  await preview.stop();
                  update(() => playing = null);
                } : null,
              ),
            ]),
            SwitchListTile(title: const Text('الاهتزاز'), value: vibration,
              onChanged: (value) => update(() => vibration = value)),
            const Text('تُستخدم النغمة المختارة للإشعارات. الاهتزاز في آيفون يخضع لإعدادات النظام.',
              style: TextStyle(fontSize: 12)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('notification_tone', selected);
              await prefs.setBool('notification_vibration', vibration);
              if (!mounted) return;
              setState(() { _notificationTone = selected; _notificationVibration = vibration; });
              try { await _syncNotificationToneTopic(); } catch (e) { debugPrint('Tone topic sync: $e'); }
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            }, child: const Text('حفظ')),
          ],
        )));
    } finally {
      await preview.stop();
      await preview.dispose();
    }
  }

  bool _validNewsUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }

  String? _notificationDestination(Map<String, dynamic> data) {
    for (final key in const ['url', 'link', 'post_url', 'permalink', 'target_url', 'deeplink']) {
      final raw = (data[key] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      final value = raw.startsWith('www.') ? 'https://$raw' : raw;
      if (_validNewsUrl(value)) return value;
    }
    final id = int.tryParse((data['post_id'] ?? data['postId'] ?? data['id'] ?? '').toString());
    if (id != null && id > 0) return 'https://www.aytamaliraq.com/?p=$id';
    return null;
  }

  void _showNotificationMessage(String title, String body) {
    if (!mounted) return;
    final heading = title.trim().isEmpty ? 'إشعار من جمعية التعاون الخيرية' : title.trim();
    final fullBody = body.trim();
    // The dialog must be presented after the app has completed its first
    // frame, including when tapping a notification that cold-started it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(heading, textAlign: TextAlign.right),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .65,
            ),
            child: SingleChildScrollView(
              child: SelectionArea(
                child: Text(
                  fullBody.isEmpty ? 'لديك إشعار جديد من الجمعية.' : fullBody,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 16, height: 1.65),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    });
    // Ensure a frame is requested even when the tap arrives after startup.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _openNotificationData(Map<String, dynamic> data,
      {String? fallbackTitle, String? fallbackBody}) {
    final url = _notificationDestination(data);
    if (url != null) {
      _openNotificationUrl(url);
      return;
    }
    if ((data['screen'] ?? '').toString() == 'message' ||
        (defaultTargetPlatform == TargetPlatform.iOS && (fallbackTitle != null || fallbackBody != null))) {
      _showNotificationMessage(
        (data['title'] ?? fallbackTitle ?? '').toString(),
        (data['body'] ?? fallbackBody ?? '').toString(),
      );
    }
  }

  void _openNotificationNews(RemoteMessage message) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(_openIosNotificationFromInbox(message));
      return;
    }
    _openNotificationData(
      message.data,
      fallbackTitle: message.notification?.title,
      fallbackBody: message.notification?.body,
    );
  }

  Future<void> _openIosNotificationFromInbox(RemoteMessage message) async {
    final data = Map<String, dynamic>.from(message.data);
    final id = (data['notification_id'] ?? '').toString();
    final title = (data['title'] ?? message.notification?.title ?? '').toString().trim();
    final body = (data['body'] ?? message.notification?.body ?? '').toString().trim();
    final tapKey = id.isNotEmpty ? id : '$title|$body';
    final now = DateTime.now();
    if (tapKey == _lastIosTapKey && _lastIosTapAt != null &&
        now.difference(_lastIosTapAt!).inSeconds < 15) return;
    _lastIosTapKey = tapKey;
    _lastIosTapAt = now;
    Map<String, dynamic>? match;
    if (_notificationDestination(data) == null) {
      try {
        final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
          final items = (decoded['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final matches = items.where((item) => id.isNotEmpty
              ? _inboxId(item) == id
              : title.isNotEmpty && body.isNotEmpty &&
                (item['title'] ?? '').toString().trim() == title &&
                (item['body'] ?? '').toString().trim() == body).toList();
          if (matches.length == 1) match = matches.first;
        }
      } catch (error) {
        debugPrint('iOS notification inbox lookup: $error');
      }
    }
    if (!mounted) return;
    final readId = match == null ? id : _inboxId(match);
    if (readId.isNotEmpty) {
      setState(() => _readInbox.add(readId));
      unawaited(_saveInboxState());
    }
    _openNotificationData(match ?? data, fallbackTitle: title, fallbackBody: body);
  }

  bool _isPaymentUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    return path.contains('/cart') || path.contains('/checkout') ||
        path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
  }

  void _openNotificationUrl(String url) {
    if (!_validNewsUrl(url) || !mounted) return;
    // WP posts open in the native detail screen; other HTTPS links in-app.
    unawaited(_openSlideUrl(url));
  }

  // Open a slider destination as its actual content, not the news index.
  // WordPress posts use the native detail view; other site pages stay in-app.
  Future<void> _openSlideUrl(String url) async {
    final input = url.trim();
    final original = Uri.tryParse(input.startsWith('www.') ? 'https://$input' : input);
    if (original == null || !['http', 'https'].contains(original.scheme) ||
        original.host.isEmpty || !mounted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط الشريحة غير صالح. يرجى تصحيحه من إعدادات السلايدر.')));
      return;
    }
    final isCharitySite = ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(original.host.toLowerCase());
    final cleanParams = Map<String, String>.from(original.queryParameters)
      ..remove('preview') ..remove('preview_id') ..remove('preview_nonce');
    final uri = original.replace(scheme: 'https', queryParameters: cleanParams.isEmpty ? null : cleanParams);
    if (defaultTargetPlatform == TargetPlatform.iOS && _isPaymentUrl(uri.toString())) return;
    if (!isCharitySite) {
      setState(() { selectedItem = null; wpSelectedCategory = null; checkoutUrl = uri.toString(); _isSlideDestination = true; });
      return;
    }
    final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    final slug = segments.isEmpty ? '' : segments.last;
    final id = int.tryParse(uri.queryParameters['p'] ?? uri.queryParameters['page_id'] ?? original.queryParameters['preview_id'] ?? '');
    // Resolve legacy /index.php?p=123 and modern permalinks into native content.
    for (final type in const ['posts', 'pages']) {
      try {
        final endpoint = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/$type');
        final target = id != null && id > 0
            ? endpoint.replace(path: '${endpoint.path}/$id', queryParameters: {'_embed': '1'})
            : endpoint.replace(queryParameters: {'slug': slug, '_embed': '1'});
        if (id == null && (slug.isEmpty || slug == 'index.php')) continue;
        final response = await http.get(target).timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final Map<String, dynamic>? item = data is Map
            ? Map<String, dynamic>.from(data)
            : data is List && data.isNotEmpty && data.first is Map
                ? Map<String, dynamic>.from(data.first as Map) : null;
        if (item != null && mounted) {
          _openNewsPost(item);
          return;
        }
      } catch (error) {
        debugPrint('Slider $type lookup: $error');
      }
    }
    if (!mounted) return;
    // Custom WordPress content types may not be exposed by the standard
    // posts/pages endpoints. Show the linked content in a focused in-app view.
    setState(() {
      selectedItem = null;
      wpSelectedCategory = null;
      checkoutUrl = uri.toString();
      _isSlideDestination = true;
    });
  }

  Timer? _nativeTapTimer;
  bool _nativeTapReading = false;
  String _lastIosTapKey = '';
  DateTime? _lastIosTapAt;

  Future<void> _consumeNativeIosTap() async {
    if (!mounted || _nativeTapReading || defaultTargetPlatform != TargetPlatform.iOS) return;
    _nativeTapReading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString('altaawun_native_tap');
      if (raw == null || !mounted) return;
      await prefs.remove('altaawun_native_tap');
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (mounted) await _openIosNotificationFromInbox(RemoteMessage(data: data));
    } catch (error) {
      debugPrint('Native iOS tap: $error');
    } finally {
      _nativeTapReading = false;
    }
  }

  void _consumeIosTap() {
    if (!mounted || _pendingIosTap.value == null) return;
    final message = _pendingIosTap.value!;
    _pendingIosTap.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotificationNews(message);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onLocalNotificationTap() {
    final payload = notificationTapUrl.value;
    if (payload == null || payload.isEmpty) return;
    notificationTapUrl.value = null;
    if (payload.startsWith('altaawun_message:')) {
      try {
        final decoded = jsonDecode(payload.substring('altaawun_message:'.length));
        if (decoded is Map) {
          _showNotificationMessage(
            (decoded['title'] ?? '').toString(),
            (decoded['body'] ?? '').toString(),
          );
          return;
        }
      } catch (error) {
        debugPrint('Invalid notification message payload: $error');
      }
      return;
    }
    _openNotificationUrl(payload);
  }


  List<Map<String, dynamic>> _inbox = [];
  Set<String> _readInbox = {};
  Set<String> _hiddenInbox = {};
  bool _inboxBusy = false;
  String _inboxId(Map<String, dynamic> item) => (item['notification_id'] ?? '').toString();
  int get _unreadInbox => _inbox.where((item) => !_readInbox.contains(_inboxId(item)) && !_hiddenInbox.contains(_inboxId(item))).length;
  Future<void> _refreshInbox() async {
    if (_inboxBusy) return;
    _inboxBusy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _readInbox = (prefs.getStringList('inbox_read_v1') ?? []).toSet();
      _hiddenInbox = (prefs.getStringList('inbox_hidden_v1') ?? []).toSet();
      final cached = prefs.getString('inbox_cache_v1');
      if (cached != null && mounted) {
        setState(() => _inbox = (jsonDecode(cached) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
      }
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final items = (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).where((e) => _inboxId(e).isNotEmpty).toList();
      await prefs.setString('inbox_cache_v1', jsonEncode(items));
      if (mounted) setState(() => _inbox = items);
    } catch (error) {
      debugPrint('Inbox refresh: $error');
    } finally {
      _inboxBusy = false;
    }
  }
  Future<void> _saveInboxState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('inbox_read_v1', _readInbox.toList());
    await prefs.setStringList('inbox_hidden_v1', _hiddenInbox.toList());
  }
  Widget _inboxIcon() => Badge(
    isLabelVisible: _unreadInbox > 0,
    label: Text(_unreadInbox.toString()),
    child: const Icon(Icons.notifications_outlined, color: green),
  );
  Future<void> _showInbox() async {
    await _refreshInbox();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (context, refreshDialog) {
        final items = _inbox.where((e) => !_hiddenInbox.contains(_inboxId(e))).toList();
        return AlertDialog(
          title: const Text('الإشعارات'),
          content: SizedBox(width: 420, height: 420, child: items.isEmpty
            ? const Center(child: Text('لا توجد إشعارات'))
            : ListView.builder(itemCount: items.length, itemBuilder: (_, index) {
                final item = items[index];
                final id = _inboxId(item);
                final read = _readInbox.contains(id);
                final image = (item['image'] ?? '').toString();
                final date = DateTime.tryParse((item['created_at'] ?? '').toString())?.toLocal();
                return ListTile(
                  leading: image.isEmpty ? Icon(read ? Icons.notifications_none : Icons.notifications_active, color: green)
                    : Image.network(image, width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.notifications)),
                  title: Text((item['title'] ?? '').toString(), style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)),
                  subtitle: Text('${item['body'] ?? ''}\n${date?.toString().split('.').first ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () {
                    setState(() => _hiddenInbox.add(id));
                    refreshDialog(() {});
                    unawaited(_saveInboxState());
                  }),
                  onTap: () {
                    setState(() => _readInbox.add(id));
                    unawaited(_saveInboxState());
                    Navigator.of(dialogContext).pop();
                    _openNotificationData(item);
                  },
                );
              })),
          actions: [
            TextButton(onPressed: () {
              setState(() => _readInbox.addAll(items.map(_inboxId)));
              refreshDialog(() {});
              unawaited(_saveInboxState());
            }, child: const Text('تحديد الكل كمقروء')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إغلاق')),
          ],
        );
      },
    ));
  }

  String _pushDiagnostic = 'جاري تسجيل الجهاز للإشعارات';
  bool _pushSetupRunning = false;
  bool _pushListenersRegistered = false;
  bool _pushTopicReady = false;
  Timer? _pushRetryTimer;
  int _pushRetryCount = 0;

  void _schedulePushRetry() {
    if (!mounted || defaultTargetPlatform != TargetPlatform.iOS || _pushRetryCount >= 5) return;
    _pushRetryTimer?.cancel();
    _pushRetryCount++;
    _pushRetryTimer = Timer(Duration(seconds: 15 * _pushRetryCount), () {
      if (mounted) unawaited(_setupPush());
    });
  }

  Future<void> _handleInitialPush(FirebaseMessaging messaging) async {
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openNotificationNews(initial);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    } catch (error) {
      debugPrint('Initial push lookup failed: $error');
    }
  }

  Future<void> _setupPush() async {
    if (_pushSetupRunning) return;
    _pushSetupRunning = true;
    _pushTopicReady = false;
    if (mounted) setState(() => _pushDiagnostic = 'جاري تهيئة Firebase');
    try {
      // A failed Firebase startup must not permanently prevent push setup.
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      debugPrint('Notification authorization: ${permission.authorizationStatus}');
      if (mounted) setState(() => _pushDiagnostic = 'صلاحية الإشعارات: ${permission.authorizationStatus}');
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true, badge: true, sound: true,
        );
      }
      // Register listeners before APNs registration completes.
      if (!_pushListenersRegistered) {
        _pushListenersRegistered = true;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          await _registerEarlyIosTaps();
        } else {
          FirebaseMessaging.onMessageOpenedApp.listen(_openNotificationNews);
          unawaited(_handleInitialPush(messaging));
        }
        messaging.onTokenRefresh.listen((value) {
          if (!mounted) return;
          setState(() => _fcmToken = value);
          unawaited(_syncNotificationToneTopic().catchError((Object error) {
            debugPrint('Push topic refresh failed: $error');
          }));
        });
        FirebaseMessaging.onMessage.listen((message) {
          if (!mounted) return;
          unawaited(_refreshInbox());
          if (defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_showForegroundNotification(message));
          }
          final url = _notificationDestination(message.data);
          final isMessage = (message.data['screen'] ?? '').toString() == 'message';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(message.notification?.title ?? 'إشعار جديد من الجمعية'),
            action: (url == null && !isMessage) ? null : SnackBarAction(
              label: isMessage && url == null ? 'عرض الرسالة' : 'قراءة الخبر',
              onPressed: () => _openNotificationNews(message),
            ),
          ));
        });
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // APNs registration is asynchronous on real iPhones. FCM token/topic
        // calls before the APNs token exists can fail and abort setup.
        String? apnsToken;
        for (var attempt = 0; attempt < 12; attempt++) {
          apnsToken = await messaging.getAPNSToken();
          if (apnsToken != null) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (apnsToken == null) {
          debugPrint('APNs token unavailable; check iOS signing and push entitlement');
          if (mounted) setState(() => _pushDiagnostic = 'تعذر تسجيل APNs. تحقق من اتصال الجهاز وأعد المحاولة.');
          return;
        }
        if (mounted) setState(() => _pushDiagnostic = 'تم تسجيل APNs؛ جاري طلب FCM');
      }
      final token = await messaging.getToken();
      if (mounted) setState(() { _fcmToken = token; _pushDiagnostic = token == null ? 'لم يُصدر Firebase رمز FCM' : 'تم تسجيل الجهاز بنجاح'; });
      if (token != null && token.isNotEmpty) {
        await _syncNotificationToneTopic();
        _pushTopicReady = true;
        _pushRetryCount = 0;
        _pushRetryTimer?.cancel();
      }
      // Foreground/tap/token listeners registered before APNs token retrieval.
    } catch (e) {
      debugPrint('FCM initialization: $e');
      if (mounted) setState(() => _pushDiagnostic = 'فشل تسجيل الإشعارات: $e');
    } finally {
      _pushSetupRunning = false;
      if (!_pushTopicReady) _schedulePushRetry();
    }
  }
  DateTime? _lastCategoryFetch;
  static const _refreshInterval = Duration(hours: 6);
  bool _fetchingCategories = false;
  int page = 0;
  final names = const ['الرئيسية', 'كفالة الأيتام', 'المدرسة والتعليم', 'التبرعات والمساهمات', 'الأخبار والأنشطة', 'الصور والفيديوهات', 'عن الجمعية', 'حسابي'];
  static const _defaultCategoryOrder = [2, 1, 3, 5, 4, 6];
  static const _categoryLabels = {
    2: 'المدرسة والتعليم', 1: 'كفالة الأيتام',
    3: 'التبرعات والمساهمات', 5: 'الصور والفيديوهات',
    4: 'الأخبار والأنشطة', 6: 'عن الجمعية',
  };
  static const _categoryIcons = {
    2: Icons.school, 1: Icons.groups, 3: Icons.volunteer_activism,
    5: Icons.photo_library, 4: Icons.article, 6: Icons.menu_book,
  };
  List<int> categoryOrder = List.of(_defaultCategoryOrder);
  Set<int> hiddenCategories = {};
  Map<int, String> customCategories = {};
  int? customPage;
  List<Map<String, dynamic>> wpCategories = [];
  List<String> wpCategoryOrder = [];
  Set<String> wpHiddenCategories = {};
  Map<String, int> wpCategoryColors = {};
  Map<String, int> wpCategoryTextColors = {};
  Map<String, int> wpCategoryIconColors = {};
  Map<String, dynamic> remoteTileSettings = {};
  static const _remoteIcons = <String, IconData>{'school': Icons.school, 'groups': Icons.groups, 'favorite': Icons.favorite, 'volunteer_activism': Icons.volunteer_activism, 'article': Icons.article, 'photo_library': Icons.photo_library, 'menu_book': Icons.menu_book, 'home': Icons.home, 'campaign': Icons.campaign, 'public': Icons.public, 'local_library': Icons.local_library, 'auto_stories': Icons.auto_stories};
  Map<String,dynamic> _remoteTile(Map<String,dynamic> category) { final value=remoteTileSettings[_wpKey(category)]; return value is Map ? Map<String,dynamic>.from(value) : {}; }
  Color? _remoteColor(dynamic value) { if(value is! String || value.length!=7 || !value.startsWith('#')) return null; final digits=int.tryParse(value.substring(1),radix:16); return digits==null ? null : Color(0xFF000000 | digits); }
  double _remoteSize(dynamic value,double fallback,double min,double max) => value is num ? value.toDouble().clamp(min,max) : fallback;
  Widget _remoteTileIcon(Map<String,dynamic> category,double fallback) {
    final tile=_remoteTile(category); final size=_remoteSize(tile['icon_size'],fallback,24,100);
    final color=Color(wpCategoryIconColors[_wpKey(category)] ?? 0xFF075C39);
    final url=tile['image_url'];
    final fallbackIcon=Icon(_remoteIcons[tile['icon']] ?? _categoryIcon(category['name'].toString()),size:size,color:color);
    if(url is String && url.startsWith('https://')) return Image.network(url,width:size,height:size,fit:BoxFit.contain,errorBuilder:(_,__,___)=>fallbackIcon);
    return fallbackIcon;
  }
  Future<void> _loadRemoteTiles() async {
    try {
      final response=await http.get(Uri.parse('$_site/wp-json/altaawun/v1/tiles')).timeout(const Duration(seconds:12));
      if(response.statusCode!=200)return;
      final decoded=jsonDecode(utf8.decode(response.bodyBytes));
      if(decoded is! Map)return;
      final settings=Map<String,dynamic>.from(decoded);
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString('altaawun_remote_tiles',jsonEncode(settings));
      if(mounted)setState(()=>remoteTileSettings=settings);
    } catch (_) {}
  }
  Future<void> _restoreRemoteTiles() async {
    final prefs=await SharedPreferences.getInstance();
    try {
      final cached=jsonDecode(prefs.getString('altaawun_remote_tiles') ?? '{}');
      if(cached is Map && mounted)setState(()=>remoteTileSettings=Map<String,dynamic>.from(cached));
    } catch (_) {}
    await _loadRemoteTiles();
  }

  static const _textColors = <Color>[
    Color(0xFF111111), Color(0xFF00552F), Color(0xFF9B1C1C),
    Color(0xFF163C8C), Color(0xFF663399), Color(0xFFFFFFFF),
  ];
  static const _tileColors = <Color>[
    Color(0xFFE3F2E9), Color(0xFFCDE7D8), Color(0xFFF8F7F1),
  ];
  Color _tileColor(Map<String, dynamic> category) {
    final custom = wpCategoryColors[_wpKey(category)];
    if (custom != null) return Color(custom);
    final index = _orderedWpCategories.indexOf(category);
    return _tileColors[(index < 0 ? 0 : index) % _tileColors.length];
  }
  String _wpKey(Map<String, dynamic> c) => '${c['type']}:${c['id']}';
  List<Map<String, dynamic>> get _orderedWpCategories {
    final items = [...wpCategories]..sort((a,b) {
      final ai=wpCategoryOrder.indexOf(_wpKey(a));
      final bi=wpCategoryOrder.indexOf(_wpKey(b));
      if(ai<0 && bi<0) return 0;
      if(ai<0) return 1;
      if(bi<0) return -1;
      return ai.compareTo(bi);
    });
    return items.where((c)=>!wpHiddenCategories.contains(_wpKey(c))).toList();
  }
  bool wpLoading = true;
  String? wpError;
  int? wpSelectedCategory;
  String? wpSelectedTitle;
  String wpSelectedType = 'category';
  Map<String, dynamic>? selectedItem;
  String? checkoutUrl;
  bool _isSlideDestination = false;
  bool _quickDonationOpen = false;
  static const String _site = 'https://aytamaliraq.com';

  Future<void> _loadWordPressCategories({bool silent = false}) async {
    if (_fetchingCategories) return;
    if (silent && _lastCategoryFetch != null &&
        DateTime.now().difference(_lastCategoryFetch!) < _refreshInterval) return;
    _fetchingCategories = true;
    if (!silent && mounted) setState(() { wpLoading = true; wpError = null; });
    try {
      final response = await http.get(
        Uri.parse('$_site/wp-json/altaawun/v1/categories'),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['categories'] is! List) {
        throw const FormatException('Invalid categories response');
      }
      final categories = <Map<String, dynamic>>[];
      for (final item in decoded['categories'] as List) {
        if (item is Map && item['id'] is num && item['name'] is String) {
          categories.add({'id': (item['id'] as num).toInt(), 'name': item['name'] as String, 'type': item['type'] == 'product_cat' ? 'product_cat' : 'category'});
        }
      }
      _lastCategoryFetch = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wp_categories_cache', jsonEncode(categories));
      if (!mounted) return;
      setState(() { wpCategories = categories; wpLoading = false; wpError = null; });
    } catch (_) {
      if (!mounted) return;
      if (!silent || wpCategories.isEmpty) {
        setState(() { wpError = 'تعذر تحميل تصنيفات الجمعية. تحقق من الاتصال بالإنترنت وحاول مرة أخرى.'; wpLoading = false; });
      }
    } finally {
      _fetchingCategories = false;
    }
  }

  void _openWordPressCategory(int id, String title, String type) {
    setState(() { selectedItem = null; checkoutUrl = null; wpSelectedCategory = id; wpSelectedTitle = title; wpSelectedType = type; page = 0; customPage = null; });
  }

  String _plainText(String html) => html
      .replaceAll('&amp;#', '&#')
      .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|[0-9]+);?'), (match) {
        final value = match.group(1)!;
        final code = value.startsWith('x')
            ? int.tryParse(value.substring(1), radix: 16)
            : int.tryParse(value);
        if (code == null || code < 32 || code > 0x10FFFF ||
            (code >= 0xD800 && code <= 0xDFFF)) return match.group(0)!;
        return String.fromCharCode(code);
      })
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&nbsp;', ' ');

  Widget _inAppDetails() {
    final item = selectedItem!;
    final isProduct = wpSelectedType == 'product_cat';
    final title = isProduct ? (item['name'] ?? '').toString()
        : _plainText((item['title']?['rendered'] ?? '').toString());
    final content = isProduct ? (item['full_description'] ?? item['description'] ?? '').toString()
        : (item['content']?['rendered'] ?? '').toString();
    final image = isProduct ? (item['image'] ?? '').toString() : _postImage(item);
    final price = (item['price'] ?? '').toString();
    final link = (item['link'] ?? '').toString();
    final uri = Uri.tryParse(link);
    final valid = uri != null && uri.scheme == 'https' &&
        (uri.host == 'aytamaliraq.com' || uri.host == 'www.aytamaliraq.com');
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextButton.icon(onPressed: () => setState(() => selectedItem = null),
        icon: const Icon(Icons.arrow_forward), label: Text(page == 4 && wpSelectedCategory == null ? 'العودة إلى الأخبار' : 'العودة إلى التصنيف')),
      if (image.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(14),
        child: Image.network(image, height: 240, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported, size: 60))),
      const SizedBox(height: 12),
      if (!isProduct) const Padding(padding: EdgeInsets.only(bottom: 10),
        child: Text('تفاصيل الخبر', style: TextStyle(fontSize: 16, color: green, fontWeight: FontWeight.bold))),
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.35)),
      if (price.isNotEmpty && defaultTargetPlatform != TargetPlatform.iOS) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(_plainText(price), style: const TextStyle(fontSize: 19, color: green))),
      if (content.isNotEmpty && isProduct) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_plainText(content), style: const TextStyle(fontSize: 16, height: 1.7))),
      if (content.isNotEmpty && !isProduct) SizedBox(height: MediaQuery.sizeOf(context).height * 0.72, child: _HtmlContent(content: content, onLink: (url) {
        final uri = Uri.tryParse(url);
        if (uri == null || uri.scheme != 'https') return;
        if (uri.host != 'aytamaliraq.com' && uri.host != 'www.aytamaliraq.com') return;
        final path = uri.path.toLowerCase();
        final isDonation = path.contains('/checkout') || path.contains('/cart') ||
            path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
        if (isDonation && defaultTargetPlatform != TargetPlatform.iOS) setState(() => checkoutUrl = url);
      })),
      if (isProduct && defaultTargetPlatform != TargetPlatform.iOS) FilledButton.icon(
        onPressed: valid ? () async {
          final productId = int.tryParse((item['id'] ?? '').toString());
          final productType = (item['type'] ?? 'simple').toString();
          // Simple sponsorships go directly to the cart, not to a full
          // WordPress product page containing unrelated links and products.
          final isSponsorship = RegExp(r'يتيم|يتيمة|أيتام|ايتام|كفال|orphan|sponsor', caseSensitive: false).hasMatch('$title ${wpSelectedTitle ?? ""}');
          int months = 1;
          if (isSponsorship && productId != null && productId > 0 && productType == 'simple') {
            final choice = await showDialog<int>(context: context, builder: (ctx) => SimpleDialog(
              title: const Text('اختر مدة الكفالة'),
              children: [for (final m in [1, 3, 6, 12]) SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, m),
                child: Text(m == 1 ? 'شهر واحد' : m == 12 ? 'سنة كاملة' : '$m أشهر'))],
            ));
            if (choice == null || !mounted) return;
            months = choice;
          }
          final target = productId != null && productId > 0 && productType == 'simple'
              ? 'https://www.aytamaliraq.com/cart/?add-to-cart=$productId&quantity=$months'
              : link;
          setState(() => checkoutUrl = target);
        } : null,
        icon: const Icon(Icons.volunteer_activism_outlined), label: const Text('اختيار الكفالة وإضافتها للسلة')),
    ]);
  }

  Widget _inAppCheckout() => Column(children: [
    TextButton.icon(onPressed: () => setState(() => checkoutUrl = null),
      icon: const Icon(Icons.arrow_forward), label: const Text('العودة إلى التطبيق')),
    Expanded(child: _CheckoutContent(key: ValueKey('$checkoutUrl/$_isSlideDestination'), url: checkoutUrl ?? 'https://www.aytamaliraq.com/cart/', allowSiteNavigation: _isSlideDestination, onPageNotFound: () {
      if (!mounted || !_isSlideDestination) return;
      setState(() { checkoutUrl = null; _isSlideDestination = false; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر العثور على الصفحة أو الخبر')));
    }, onCartCount: (count) {
      if (mounted && _cartCount != count) setState(() => _cartCount = count);
    })),
  ]);

  String _postImage(dynamic post) {
    if (post is! Map) return '';
    final direct = (post['featured_image_url'] ?? '').toString();
    if (direct.isNotEmpty) return direct;
    final embedded = post['_embedded'];
    if (embedded is Map) {
      final media = embedded['wp:featuredmedia'];
      if (media is List && media.isNotEmpty && media.first is Map) {
        final image = (media.first['source_url'] ?? '').toString();
        if (image.isNotEmpty) return image;
      }
    }
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    final match = RegExp(r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)''',
      caseSensitive: false).firstMatch(content);
    final src = (match?.group(1) ?? '').replaceAll('&amp;', '&');
    if (src.isEmpty) {
      final youtube = RegExp(
        r'''(?:youtube\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})''',
        caseSensitive: false).firstMatch(content.replaceAll('&amp;', '&'));
      if (youtube != null) return 'https://img.youtube.com/vi/${youtube.group(1)}/hqdefault.jpg';
    }
    if (src.startsWith('//')) return 'https:$src';
    if (src.startsWith('/')) return '$_site$src';
    return src.startsWith('https://') || src.startsWith('http://') ? src : '';
  }

  bool _postHasVideo(dynamic post) {
    if (post is! Map) return false;
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    return RegExp(r'<video\b|<iframe\b|youtube\.com|youtu\.be|vimeo\.com|\.mp4',
      caseSensitive: false).hasMatch(content);
  }

  String _selectedCategoryImage() {
    for (final category in wpCategories) {
      if (category['id'] == wpSelectedCategory &&
          category['type'] == wpSelectedType) {
        return (category['image'] ?? '').toString();
      }
    }
    return '';
  }

  Widget _wordPressPosts() {
    final id = wpSelectedCategory!;
    final isProducts = wpSelectedType == 'product_cat';
    return FutureBuilder<http.Response>(
      key: ValueKey(id),
      future: http.get(Uri.parse(isProducts
        ? '$_site/wp-json/altaawun/v1/products?category=$id'
        : '$_site/wp-json/wp/v2/posts?categories=$id&per_page=30&_embed=1')).timeout(const Duration(seconds: 15)),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || snapshot.data?.statusCode != 200) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('تعذر تحميل مقالات هذا التصنيف'),
            TextButton(onPressed: () => setState(() {}), child: const Text('إعادة المحاولة')),
            TextButton(onPressed: () => go(0), child: const Text('العودة للرئيسية')),
          ]));
        }
        try {
          final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
          final posts = isProducts ? (decoded['products'] as List) : (decoded as List);
          return ListView(children: [
            ListTile(
              leading: _selectedCategoryImage().isNotEmpty
                  ? ClipRRect(borderRadius: BorderRadius.circular(8),
                      child: Image.network(_selectedCategoryImage(), width: 62,
                        height: 62, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(Icons.folder)))
                  : const Icon(Icons.folder_outlined, color: green),
              title: Text(wpSelectedTitle ?? 'التصنيف',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 21)),
              trailing: IconButton(icon: const Icon(Icons.home), onPressed: () => go(0))),
            if (posts.isEmpty) const Padding(
              padding: EdgeInsets.all(28), child: Center(child: Text('لا توجد مقالات في هذا التصنيف حاليًا'))),
            for (final post in posts) ...[
              InkWell(
                onTap: () => setState(() => selectedItem = Map<String, dynamic>.from(post as Map)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 94, height: 82,
                        child: Stack(children: [
                          Positioned.fill(child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: (isProducts ? (post['image'] ?? '').toString() : _postImage(post)).isNotEmpty
                              ? Image.network(isProducts ? (post['image'] ?? '').toString() : _postImage(post),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined, color: green))
                              : const Icon(Icons.image_outlined, color: green),
                          )),
                          if (!isProducts && _postHasVideo(post))
                            const Positioned(bottom: 4, right: 4,
                              child: Icon(Icons.play_circle_fill, color: Colors.white, size: 26)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isProducts ? (post['name'] ?? '').toString()
                              : _plainText((post['title']?['rendered'] ?? '').toString()),
                            maxLines: 3, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.3)),
                          const SizedBox(height: 7),
                          Text(isProducts ? (post['price'] ?? '').toString()
                              : (wpSelectedTitle ?? 'أخبار'),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          if (!isProducts && (post['date'] ?? '').toString().isNotEmpty)
                            Text((post['date'] ?? '').toString().split('T').first,
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, indent: 14, endIndent: 14),
            ],
          ]);
        } catch (_) {
          return const Center(child: Text('تعذر قراءة بيانات المقالات'));
        }
      },
    );
  }
  String _labelFor(int id) => customCategories[id] ?? _categoryLabels[id] ?? 'تصنيف';

  @override
  void initState() {
    super.initState();
    unawaited(_refreshInbox());
    _loadAppSlides();
    _loadCategorySettings();
    _restoreRemoteTiles();
    // Restore the saved topic preference before subscribing to Firebase topics.
    unawaited(_restorePushPreferencesAndRegister());
    _pendingIosTap.addListener(_consumeIosTap);
    _consumeIosTap();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_consumeNativeIosTap()));
      _nativeTapTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          unawaited(_consumeNativeIosTap());
        }
      });
    }
    notificationTapUrl.addListener(_onLocalNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLocalNotificationTap());
    WidgetsBinding.instance.addObserver(this);
    _loadCachedWordPressCategories();
  }

  Future<void> _loadCachedWordPressCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('wp_categories_cache');
    if (cached != null) {
      try {
        final items = jsonDecode(cached) as List;
        if (mounted) {
          setState(() {
            wpCategories = items.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            wpLoading = false;
          });
        }
      } catch (_) {}
    }
    await _loadWordPressCategories(silent: cached != null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshInbox());
      _loadWordPressCategories(silent: true);
      _loadRemoteTiles();
      // APNs may register after the first startup attempt; retry on resume.
      if (!_pushSetupRunning && (_fcmToken == null || defaultTargetPlatform == TargetPlatform.iOS)) {
        _pushRetryCount = 0;
        unawaited(_setupPush());
      }
    }
  }

  @override
  void dispose() {
    _slideTimer?.cancel();
    _pushRetryTimer?.cancel();
    _nativeTapTimer?.cancel();
    _pendingIosTap.removeListener(_consumeIosTap);
    notificationTapUrl.removeListener(_onLocalNotificationTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    // Reset legacy saved tile overrides once (including former yellow).
    // Subsequent manual customization remains persistent.
    if (!(prefs.getBool('home_palette_nov2026_migrated') ?? false)) {
      await prefs.remove('home_wp_category_colors');
      await prefs.remove('home_wp_category_text_colors');
      await prefs.remove('home_wp_category_icon_colors');
      await prefs.setBool('home_palette_nov2026_migrated', true);
    }
    final savedOrder = prefs.getStringList('home_category_order');
    final savedTileSize = prefs.getString('home_tile_size') ?? 'medium';
    final parsed = savedOrder?.map(int.tryParse).whereType<int>().toList();
    final savedHidden = prefs.getStringList('home_category_hidden') ?? [];
    final savedCustom = prefs.getStringList('home_custom_categories') ?? [];
    final custom = <int, String>{};
    for (final item in savedCustom) {
      final separator = item.indexOf('|');
      if (separator < 0) continue;
      final id = int.tryParse(item.substring(0, separator));
      final name = item.substring(separator + 1).trim();
      if (id != null && id >= 100 && name.isNotEmpty) custom[id] = name;
    }
    if (!mounted) return;
    setState(() {
      _homeTileSize = ['small', 'medium', 'large'].contains(savedTileSize) ? savedTileSize : 'medium';
      wpCategoryOrder = prefs.getStringList('home_wp_category_order') ?? [];
      wpHiddenCategories = (prefs.getStringList('home_wp_category_hidden') ?? []).toSet();
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_colors') ?? '{}') as Map;
        wpCategoryColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_text_colors') ?? '{}') as Map;
        wpCategoryTextColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryTextColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_icon_colors') ?? '{}') as Map;
        wpCategoryIconColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryIconColors = {}; }
      customCategories = custom;
      final valid = {..._defaultCategoryOrder, ...custom.keys};
      if (parsed != null && parsed.toSet().length == parsed.length &&
          parsed.toSet().containsAll(valid) && valid.containsAll(parsed)) {
        categoryOrder = parsed;
      } else {
        categoryOrder = [..._defaultCategoryOrder, ...custom.keys];
      }
      hiddenCategories = savedHidden.map(int.tryParse).whereType<int>()
          .where(valid.contains).toSet();
    });
  }

  Future<void> _saveCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('home_tile_size', _homeTileSize);
    await prefs.setStringList('home_wp_category_order', wpCategoryOrder);
    await prefs.setStringList('home_wp_category_hidden', wpHiddenCategories.toList());
    await prefs.setString('home_wp_category_colors', jsonEncode(wpCategoryColors));
    await prefs.setString('home_wp_category_text_colors', jsonEncode(wpCategoryTextColors));
    await prefs.setString('home_wp_category_icon_colors', jsonEncode(wpCategoryIconColors));
    await prefs.setStringList('home_category_order',
        categoryOrder.map((id) => '$id').toList());
    await prefs.setStringList('home_category_hidden',
        hiddenCategories.map((id) => '$id').toList());
    await prefs.setStringList('home_custom_categories',
        customCategories.entries.map((e) => '${e.key}|${e.value}').toList());
  }

  void _addCategoryInline(String value, StateSetter refreshSheet) {
    final name = value.trim();
    if (name.isEmpty) return;
    final id = customCategories.keys.fold<int>(99, (max, x) => x > max ? x : max) + 1;
    refreshSheet(() {
      customCategories[id] = name;
      categoryOrder.add(id);
    });
    if (mounted) setState(() {});
    _saveCategorySettings();
  }

  void _openCustomCategory(int id) {
    setState(() { customPage = id; page = 0; });
  }

  Future<Color?> _pickCustomColor(Color initial, String title) async {
    HSVColor selected = HSVColor.fromColor(initial);
    return showDialog<Color>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 64,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: selected.toColor(),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
              ),
              const SizedBox(height: 12),
              const Text('درجة اللون'),
              Slider(
                value: selected.hue,
                min: 0, max: 360,
                onChanged: (value) => refresh(() => selected = selected.withHue(value)),
              ),
              const Text('قوة اللون'),
              Slider(
                value: selected.saturation,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withSaturation(value)),
              ),
              const Text('الإضاءة'),
              Slider(
                value: selected.value,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withValue(value)),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected.toColor()),
              child: const Text('حفظ اللون'),
            ),
          ],
        ),
      ),
    );
  }

  void _manageCategories() {
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final items = [...wpCategories]..sort((a,b) {
            final ai=wpCategoryOrder.indexOf(_wpKey(a));
            final bi=wpCategoryOrder.indexOf(_wpKey(b));
            if(ai<0 && bi<0) return 0;
            if(ai<0) return 1;
            if(bi<0) return -1;
            return ai.compareTo(bi);
          });
          return SafeArea(child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .76,
            child: Column(children: [
              const Padding(padding: EdgeInsets.all(12), child: Text(
                'تخصيص الواجهة الرئيسية',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('اختر من تصنيفات WordPress الموجودة فقط، واسحب لتغيير ترتيب ظهورها في الصفحة الرئيسية.')),
              Padding(padding: const EdgeInsets.all(12), child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value:'small',label:Text('صغير')),
                  ButtonSegment(value:'medium',label:Text('متوسط')),
                  ButtonSegment(value:'large',label:Text('كبير')),
                ],
                selected: {_homeTileSize},
                onSelectionChanged: (values) {
                  refreshSheet(() => _homeTileSize = values.first);
                  setState(() {});
                  _saveCategorySettings();
                },
              )),
              Expanded(child: items.isEmpty
                ? const Center(child: Text('لا توجد تصنيفات محمّلة من WordPress. افتح تصنيفات التطبيق لتحديثها.'))
                : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorder: (oldIndex,newIndex) {
                    if(newIndex>oldIndex) newIndex--;
                    final moved=items.removeAt(oldIndex);
                    items.insert(newIndex,moved);
                    refreshSheet(() => wpCategoryOrder=items.map(_wpKey).toList());
                    setState(() {});
                    _saveCategorySettings();
                  },
                  itemBuilder: (context,index) {
                    final item=items[index];
                    final key=_wpKey(item);
                    return ListTile(
                      key: ValueKey(key),
                      leading: ReorderableDragStartListener(
                        index:index, child:const Icon(Icons.drag_handle,color:green)),
                      title: Text(item['name'] as String),
                      subtitle: Text(item['type']=='product_cat'?'تصنيف منتجات':'تصنيف مقالات'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'اختيار لون المربع',
                          icon: Icon(Icons.palette, color: Color(wpCategoryColors[key] ?? 0xFF006633)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryColors[key] ?? 0xFFE3F2E9),
                              'لون خلفية المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الكتابة',
                          icon: Icon(Icons.format_color_text, color: Color(wpCategoryTextColors[key] ?? 0xFF075C39)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryTextColors[key] ?? 0xFF075C39),
                              'لون كتابة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryTextColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الأيقونة',
                          icon: Icon(Icons.auto_awesome, color: Color(wpCategoryIconColors[key] ?? 0xFF00642D)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryIconColors[key] ?? 0xFF00642D),
                              'لون أيقونة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryIconColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        Switch(
                        value: !wpHiddenCategories.contains(key),
                        onChanged: (visible) {
                          refreshSheet(() {
                            if(visible) {wpHiddenCategories.remove(key);}
                            else {wpHiddenCategories.add(key);}
                          });
                          setState(() {});
                          _saveCategorySettings();
                        },
                      ),
                      ]),
                    );
                  },
                )),
              Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                TextButton(onPressed: () {
                  refreshSheet(() {
                    wpCategoryOrder=[];
                    wpHiddenCategories.clear();
                    _homeTileSize='medium';
                    wpCategoryColors.clear();
                    wpCategoryTextColors.clear();
                    wpCategoryIconColors.clear();
                  });
                  setState(() {});
                  _saveCategorySettings();
                }, child: const Text('استعادة الافتراضي')),
                const Spacer(),
                FilledButton(onPressed: () async {
                  await _saveCategorySettings();
                  if(sheetContext.mounted) Navigator.pop(sheetContext);
                }, child: const Text('حفظ')),
              ])),
            ]),
          ));
        },
      ),
    );
  }

  void _openVoiceAssistant() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CharityVoiceAssistant(
        onNavigate: (destination) {
          go(destination);
          Navigator.of(context).pop();
        },
        onOpenPost: (post) {
          _openNewsPost(post);
          Navigator.of(context).pop();
        },
      ),
    ));
  }

  void _openCart() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() { checkoutUrl = 'https://www.aytamaliraq.com/cart/'; _cartRefreshKey++; });
  }

  void _openQuickDonation() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() {
      page = 3;
      customPage = null;
      wpSelectedCategory = null;
      selectedItem = null;
      checkoutUrl = null;
      _isSlideDestination = false;
      _quickDonationOpen = true;
    });
  }

  void _openQuickDonationCheckout(String url) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' ||
        !['aytamaliraq.com', 'www.aytamaliraq.com'].contains(uri.host.toLowerCase()) ||
        !uri.queryParameters.containsKey('altaawun_qd') ||
        !uri.queryParameters.containsKey('qd_sig')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذر فتح رابط الدفع المعتمد من موقع الجمعية.'),
      ));
      return;
    }
    setState(() {
      checkoutUrl = url;
      _isSlideDestination = false;
      _cartRefreshKey++;
    });
  }

  Widget _quickDonationPage() => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      TextButton.icon(
        onPressed: () => go(3),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى التبرعات والمساهمات'),
      ),
      const SizedBox(height: 8),
      AltaawunQuickDonation(onCheckoutUrl: _openQuickDonationCheckout),
    ],
  );

  void go(int value) => setState(() {
    page = value;
    customPage = null;
    wpSelectedCategory = null;
    selectedItem = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    _quickDonationOpen = false;
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    // Only the homepage header uses the approved horizontal arrangement.
    // All other pages retain their original AppBar and the homepage body is unchanged.
    appBar: page == 0 && customPage == null &&
        wpSelectedCategory == null && selectedItem == null &&
        checkoutUrl == null
      ? PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 96,
              decoration: const BoxDecoration(
                color: Colors.white,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LayoutBuilder(builder: (headerContext, constraints) {
                final compact = constraints.maxWidth < 380;
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(children: [
                    _Emblem(size: compact ? 66 : 76),
                    Container(
                      width: 2,
                      height: compact ? 56 : 65,
                      color: const Color(0xFF075C39),
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    Expanded(child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('جمعية التعاون الخيرية',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 14 : 17,
                              fontWeight: FontWeight.w900,
                              height: 1.3,
                            )),
                          const SizedBox(height: 3),
                          Text('نصنع لهم مستقبلًا أفضل',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 10 : 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            )),
                        ],
                      ),
                    )),
                    IconButton(
                      tooltip: 'الإشعارات',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: _inboxIcon(),
                      onPressed: _showInbox,
                    ),
                    // The custom homepage AppBar must also expose the cart.
                    // Previously only the secondary AppBar had this action.
                    if (defaultTargetPlatform != TargetPlatform.iOS)
                      IconButton(
                        tooltip: 'سلة الكفالات والتبرعات',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40, minHeight: 42),
                        onPressed: _openCart,
                        icon: Badge(
                          isLabelVisible: _cartCount != null && _cartCount! > 0,
                          label: Text((_cartCount ?? 0).toString()),
                          child: const Icon(Icons.volunteer_activism_outlined,
                            color: Color(0xFF075C39)),
                        ),
                      ),
                    Builder(builder: (menuContext) => IconButton(
                      tooltip: 'القائمة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: const Icon(Icons.menu,
                        color: Color(0xFF075C39)),
                      onPressed: () => Scaffold.of(menuContext).openDrawer(),
                    )),
                  ]),
                );
              }),
            ),
          ),
        )
      : AppBar(
      toolbarHeight: page == 0 ? 154 : 86,
      backgroundColor: Colors.white,
      foregroundColor: deepGreen,
      leading: Builder(builder: (context) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer())),
      titleSpacing: 0,
      title: page == 0 ? const Column(mainAxisSize: MainAxisSize.min, children: [
        // Keep emblem at its intended size; shrink text only if necessary.
        _Emblem(size: 86),
        SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, child: Text('جمعية التعاون الخيرية',
          maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
        FittedBox(fit: BoxFit.scaleDown, child: Text('مدرسة الأيتام وكفالتهم',
          maxLines: 1, style: TextStyle(fontSize: 12))),
      ]) : Text(names[page], style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      actions: [if (defaultTargetPlatform != TargetPlatform.iOS) IconButton(
        tooltip: 'سلة الكفالات والتبرعات',
        onPressed: _openCart,
        icon: Badge(
          isLabelVisible: _cartCount != null && _cartCount! > 0,
          label: Text((_cartCount ?? 0).toString()),
          child: const Icon(Icons.volunteer_activism_outlined, color: green),
        ),
      ), if (page == 0) IconButton(
        tooltip: 'الإشعارات',
        onPressed: _showInbox,
        icon: _inboxIcon(),
      )],
    ),
    drawer: Drawer(child: SafeArea(child: Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(24), color: green,
        child: const Column(children: [_Emblem(size: 76), SizedBox(height: 12),
          Text('جمعية التعاون الخيرية', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))])),
      ListTile(
        leading: const Icon(Icons.refresh, color: green),
        title: const Text('تصنيفات التطبيق'),
        subtitle: const Text('تُحدّث تلقائيًا من لوحة إدارة الموقع'),
        onTap: () { Navigator.pop(context); go(0); },
      ),
      if (defaultTargetPlatform != TargetPlatform.iOS) ListTile(leading: const Icon(Icons.volunteer_activism_outlined, color: green),
        title: const Text('سلة الكفالات والتبرعات'),
        onTap: () { Navigator.pop(context); _openCart(); }),
      ListTile(
        leading: const Icon(Icons.settings_outlined, color: green),
        title: const Text('الإعدادات'),
        subtitle: const Text('جميع خيارات التطبيق من صفحة حسابي'),
        onTap: () { Navigator.pop(context); go(7); _openAppSettings(); },
      ),
      Expanded(child: ListView(children: [
        for (var i = 0; i < names.length; i++)
          ListTile(
            leading: Icon(_icons[i], color: green), title: Text(names[i]),
            onTap: () { Navigator.pop(context); go(i); },
          ),
      ])),
    ]))),
    body: Stack(children: [
      IndexedStack(index: checkoutUrl == null ||
          (defaultTargetPlatform == TargetPlatform.iOS && !_isSlideDestination) ? 0 : 1, children: [
      selectedItem != null ? _inAppDetails() : wpSelectedCategory != null ? _wordPressPosts() : _quickDonationOpen ? _quickDonationPage() : customPage != null ? _customSection(customPage!) : page == 0 ? _home() : page == 7 ? _accountPage() : _section(),
      if (defaultTargetPlatform != TargetPlatform.iOS || _isSlideDestination)
          _inAppCheckout() else const SizedBox.shrink(),
      ]),
      // Separate same-origin cart reader: initialise the badge when the app starts,
      // even if the customer has not opened the visible WooCommerce checkout.
      if (defaultTargetPlatform != TargetPlatform.iOS) Offstage(
        offstage: true,
        child: SizedBox(width: 1, height: 1,
          child: _CheckoutContent(
            key: ValueKey('cart-reader-$_cartRefreshKey'),
            url: 'https://www.aytamaliraq.com/cart/',
            onCartCount: (count) {
              if (mounted && _cartCount != count) setState(() => _cartCount = count);
            },
          ),
        ),
      ),
    ]),
    bottomNavigationBar: NavigationBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      height: 72,
      selectedIndex: [0, 3, 4, 1, 7].indexOf(page) < 0 ? 0 : [0, 3, 4, 1, 7].indexOf(page),
      onDestinationSelected: (index) => go([0, 3, 4, 1, 7][index]),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
        NavigationDestination(icon: Icon(Icons.favorite_border), label: 'تبرع'),
        NavigationDestination(icon: Icon(Icons.article_outlined), label: 'الأخبار'),
        NavigationDestination(icon: Icon(Icons.volunteer_activism_outlined), label: 'كفالة'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'حسابي'),
      ],
    ),
  );

  static const _icons = [
    Icons.home, Icons.favorite, Icons.school, Icons.volunteer_activism,
    Icons.article, Icons.photo_library, Icons.menu_book, Icons.person_outline,
  ];

  Widget _customSection(int id) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      TextButton.icon(
        onPressed: () => go(0),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى الرئيسية'),
      ),
      const SizedBox(height: 30),
      const Icon(Icons.folder_open, size: 86, color: green),
      const SizedBox(height: 18),
      Text(_labelFor(id), textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      const Text('هذا التصنيف جاهز للعرض. يمكن ربط محتواه لاحقًا بموقع الجمعية.',
          textAlign: TextAlign.center),
    ],
  );

  IconData _categoryIcon(String name) {
    if (RegExp(r'كفال|يتيم|أيتام|ايتام').hasMatch(name)) return Icons.volunteer_activism_outlined;
    if (RegExp(r'مناشد|إنسان').hasMatch(name)) return Icons.favorite_border;
    if (RegExp(r'غذائ|سلة').hasMatch(name)) return Icons.shopping_basket_outlined;
    if (RegExp(r'مدرس|طالب|تعليم').hasMatch(name)) return Icons.school_outlined;
    if (RegExp(r'تبرع|صدقات').hasMatch(name)) return Icons.favorite_outline;
    return Icons.folder_open;
  }

  Widget _home() => ListView(padding: EdgeInsets.zero, children: [
    const SizedBox(height: 12),
    if (_appSlides.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _remoteSlider()) else Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 240, child: Stack(fit: StackFit.expand, children: [
      Image.asset(
        'assets/home_hero.jpg',
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF194B2F), Color(0xFF00642D)]))),
      ),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.centerLeft, end: Alignment.centerRight,
        colors: [Colors.transparent, Color(0xE8004C29)]))),
      Positioned(top: 28, right: 18, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: const [
          Text('بكفالتك\nنمنحهم\nمستقبلًا أفضل',
            style: TextStyle(fontSize: 29, color: Colors.white, fontWeight: FontWeight.w900, height: 1.3)),
        ],
      )),
      Positioned(bottom: 18, right: 18, child: FilledButton.icon(
        onPressed: () => go(1),
        style: FilledButton.styleFrom(backgroundColor: green, side: const BorderSide(color: Colors.white)),
        icon: const Icon(Icons.favorite_border), label: const Text('كفالة يتيم',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
      )),
    ])))),
    if (defaultTargetPlatform != TargetPlatform.iOS)
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined, size: 25),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Text('تبرع الآن', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ),
    Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      GridView.count(
        shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: _homeTileSize == 'small' ? 3 : (_homeTileSize == 'large' ? 1 : 2),
        mainAxisSpacing: 9, crossAxisSpacing: 9,
        mainAxisExtent: _orderedWpCategories.fold<double>(_homeTileSize == 'small' ? 112 : (_homeTileSize == 'large' ? 190 : 160), (height, category) { final value=_remoteSize(_remoteTile(category)['tile_height'],height,90,260); return value>height?value:height; }),
        children: [
          for (final category in _orderedWpCategories)
            Material(
              color: _tileColor(category),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openWordPressCategory(
                    category['id'] as int, category['name'] as String,
                    category['type'] as String),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _remoteTileIcon(category, _homeTileSize == 'small' ? 26 : (_homeTileSize == 'large' ? 46 : 36)),
                  const SizedBox(height: 7),
                  Flexible(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(category['name'] as String,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: _homeTileSize == 'small' ? 11 : (_homeTileSize == 'large' ? 18 : 14), fontWeight: FontWeight.bold, color: Color(wpCategoryTextColors[_wpKey(category)] ?? 0xFF075C39)))),
                  ),
                ]),
              ),
            ),
        ],
      ),
      if (wpLoading)
        const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())
      else if (wpError != null)
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Text(wpError!, textAlign: TextAlign.center),
          TextButton(onPressed: _loadWordPressCategories, child: const Text('إعادة المحاولة')),
        ]))
      else if (wpCategories.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
          child: Text('لم يتم اختيار تصنيفات للتطبيق من لوحة ووردبريس بعد.',
            textAlign: TextAlign.center)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('أحدث الأخبار', style: TextStyle(color: deepGreen, fontSize: 22, fontWeight: FontWeight.w900)),
        TextButton(onPressed: () => go(4), child: const Text('عرض الكل')),
      ]),
      _newsFeed(homePreview: true),
      Center(child: TextButton.icon(onPressed: () => go(4),
        icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأخبار'))),
    ])),
  ]);

  Widget _shortcut(IconData icon, String title, int destination, {Color color = green}) =>
    Material(color: Colors.white, borderRadius: BorderRadius.circular(14),
      child: InkWell(borderRadius: BorderRadius.circular(14), onTap: () => destination >= 100 ? _openCustomCategory(destination) : go(destination),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(height: 9),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ])));

  Widget _sponsorshipProducts() {
    final categories = wpCategories.where((c) =>
      c['type'] == 'product_cat' &&
      RegExp(r'كفال|يتيم|أيتام|ايتام|orphan|sponsor', caseSensitive: false)
        .hasMatch((c['name'] ?? '').toString())).toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(20),
        child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16),
        child: Text('لا يوجد تصنيف كفالات منشور حاليًا', textAlign: TextAlign.center));
    }
    final category = categories.first;
    final id = category['id'] as int;
    final title = (category['name'] ?? 'اكفل يتيمًا').toString();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('الأيتام المتاحون للكفالة',
        style: TextStyle(fontSize: 21, color: deepGreen, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      FutureBuilder<http.Response>(
        future: http.get(Uri.parse('$_site/wp-json/altaawun/v1/products?category=$id'))
          .timeout(const Duration(seconds: 15)),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: Padding(padding: EdgeInsets.all(20),
              child: CircularProgressIndicator()));
          }
          if (snapshot.hasError || snapshot.data?.statusCode != 200) {
            return const Text('تعذر تحميل الأيتام، تحقق من اتصال الإنترنت');
          }
          try {
            final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
            final products = (decoded['products'] as List).whereType<Map>().take(10).toList();
            if (products.isEmpty) return const Text('لا توجد كفالات منشورة حاليًا');
            return Column(children: [
              for (final product in products) Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(padding: const EdgeInsets.all(12), child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text((product['name'] ?? '').toString(), textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (defaultTargetPlatform != TargetPlatform.iOS)
                         Text(_plainText((product['price'] ?? '').toString()),
                           style: const TextStyle(fontSize: 15, color: green)),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () => setState(() {
                          wpSelectedType = 'product_cat';
                          wpSelectedCategory = id;
                          wpSelectedTitle = title;
                          selectedItem = Map<String, dynamic>.from(product);
                          checkoutUrl = null;
                        }),
                        child: Text(defaultTargetPlatform == TargetPlatform.iOS ? 'عرض التفاصيل' : 'اكفل الآن')),
                    ])),
                    const SizedBox(width: 12),
                    ClipRRect(borderRadius: BorderRadius.circular(9),
                      child: (product['image'] ?? '').toString().isNotEmpty
                        ? Image.network((product['image'] ?? '').toString(), width: 100, height: 112,
                            fit: BoxFit.cover, errorBuilder: (_, __, ___) =>
                              const SizedBox(width: 100, child: Icon(Icons.person_outline)))
                        : const SizedBox(width: 100, height: 112,
                            child: Icon(Icons.person_outline, color: green, size: 44))),
                  ]),
                )),
              TextButton.icon(
                onPressed: () => _openWordPressCategory(id, title, 'product_cat'),
                icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأيتام')),
            ]);
          } catch (_) {
            return const Text('تعذر قراءة بيانات الكفالات');
          }
        },
      ),
    ]);
  }

  Widget _donationCategories() {
    final categories = wpCategories.where((c) => c['type'] == 'product_cat').toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return Column(children: [
        const Text('لا توجد حالات تبرع أو كفالة منشورة حاليًا.'),
        TextButton.icon(onPressed: () => _loadWordPressCategories(),
          icon: const Icon(Icons.refresh), label: const Text('تحديث الحالات')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('حالات التبرع والكفالة', style: TextStyle(
        fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      for (final category in categories) Card(
        child: ListTile(
          leading: const Icon(Icons.volunteer_activism, color: green),
          title: Text((category['name'] ?? '').toString()),
          subtitle: const Text('عرض الحالات والتفاصيل'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _openWordPressCategory(
            category['id'] as int, (category['name'] ?? '').toString(), 'product_cat'),
        ),
      ),
      const Padding(padding: EdgeInsets.all(8),
        child: Text('يتم إتمام أي تبرع متاح عبر موقع الجمعية داخل التطبيق، ولا يجمع التطبيق بيانات الدفع مباشرة.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
    ]);
  }

  Future<List<Map<String, dynamic>>>? _newsCache;
  Future<List<Map<String, dynamic>>> _fetchNews() async {
    final uri = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/posts?_embed=1&per_page=50&orderby=date&order=desc');
    final response = await http.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw Exception('تعذر تحميل الأخبار');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) throw Exception('استجابة غير متوقعة');
    return data.whereType<Map<String, dynamic>>().toList();
  }

  void _refreshNews() => setState(() { _newsCache = _fetchNews(); });

  void _openNewsPost(Map<String, dynamic> post) => setState(() {
    page = 4;
    wpSelectedType = 'category';
    wpSelectedCategory = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    selectedItem = Map<String, dynamic>.from(post);
  });

  Widget _newsFeed({bool homePreview = false}) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _newsCache ??= _fetchNews(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Column(children: [
          const Text('تعذر تحميل الأخبار. تحقق من الإنترنت وحاول مجددًا.'),
          TextButton.icon(onPressed: _refreshNews, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
        ]);
      }
      final allPosts = snapshot.data ?? [];
      final posts = homePreview ? allPosts.take(10).toList() : allPosts.take(50).toList();
      if (posts.isEmpty) return const Center(child: Text('لا توجد أخبار منشورة حاليًا'));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!homePreview) Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('آخر ' + posts.length.toString() + ' خبر', textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: deepGreen))),
        for (final post in posts) Column(children: [
          InkWell(
            onTap: () => _openNewsPost(post),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_plainText((post['title']?['rendered'] ?? '').toString()),
                    textAlign: TextAlign.right, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.35)),
                  const SizedBox(height: 7),
                  Text((post['date'] ?? '').toString().split('T').first,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ])),
                const SizedBox(width: 12),
                ClipRRect(borderRadius: BorderRadius.circular(10), child:
                  _postImage(post).isNotEmpty
                    ? Image.network(_postImage(post), width: 92, height: 86, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(width: 92, height: 86,
                          child: Icon(Icons.article_outlined, color: green)))
                    : const SizedBox(width: 92, height: 86,
                        child: Icon(Icons.article_outlined, color: green, size: 35))),
              ]),
            ),
          ),
          const Divider(height: 1),
        ]),
      ]);
    },
  );

  void _openAppSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (settingsContext) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('الإعدادات'),
          backgroundColor: Colors.white,
          foregroundColor: deepGreen,
        ),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('إعدادات التطبيق', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: deepGreen)),
          ),
          ListTile(
            leading: const Icon(Icons.record_voice_over, color: green),
            title: const Text('المساعد الصوتي'),
            subtitle: const Text('التحدث والقراءة والاستماع المستمر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _openVoiceAssistant,
          ),
          ListTile(
            leading: const Icon(Icons.text_fields, color: green),
            title: const Text('الخط وحجم الكتابة'),
            subtitle: const Text('Cairo والخطوط الأخرى'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showFontPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active, color: green),
            title: const Text('الإشعارات والأصوات'),
            subtitle: const Text('النغمات والاهتزاز'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showNotificationPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.refresh, color: green),
            title: const Text('إعادة تسجيل إشعارات الآيفون'),
            subtitle: Text(_pushDiagnostic),
            trailing: const Icon(Icons.chevron_left),
            onTap: _setupPush,
          ),
          ListTile(
            leading: const Icon(Icons.copy_all_outlined, color: green),
            title: const Text('نسخ رمز اختبار الإشعارات (FCM)'),
            subtitle: const Text('لإرسال إشعار تجريبي لهذا الجهاز من Firebase'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              try {
                String? token = _fcmToken;
                if (token == null || token.isEmpty) {
                  if (defaultTargetPlatform == TargetPlatform.iOS) {
                    final apns = await FirebaseMessaging.instance.getAPNSToken();
                    if (apns == null) {
                      if (settingsContext.mounted) {
                        ScaffoldMessenger.of(settingsContext).showSnackBar(
                          const SnackBar(content: Text('رمز APNs غير جاهز. افتح التطبيق وانتظر قليلًا ثم حاول مجددًا.')),
                        );
                      }
                      return;
                    }
                  }
                  token = await FirebaseMessaging.instance.getToken();
                }
                if (token == null || token.isEmpty) {
                  throw StateError('FCM token unavailable');
                }
                await Clipboard.setData(ClipboardData(text: token));
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    const SnackBar(content: Text('تم نسخ رمز FCM. الصقه في Firebase > Test on device. لا تشاركه علنًا.')),
                  );
                }
              } catch (error) {
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    SnackBar(content: Text('تعذر الحصول على رمز FCM: $error')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.dashboard_customize, color: green),
            title: const Text('تخصيص الصفحة الرئيسية'),
            subtitle: const Text('ترتيب الأقسام وحجم المربعات وإخفاؤها'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _manageCategories,
          ),
          ListTile(
            leading: const Icon(Icons.system_update_alt, color: green),
            title: const Text('التحقق من تحديث التطبيق'),
            subtitle: const Text('البحث عن أحدث إصدار متاح في المتجر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => AppUpdateService.checkForUpdates(settingsContext, manual: true),
          ),
          const Divider(),
          FutureBuilder(
            future: AppUpdateService.installedVersion(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              final version = info == null ? '—' : info.version;
              final build = info == null ? '—' : info.buildNumber;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(children: [
                  Text('الإصدار: $version   |   رقم البناء: $build',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54)),
                  const SizedBox(height: 6),
                  const Text('By Saheb Altaai',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: green, fontWeight: FontWeight.w600)),
                ]),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('يمكن تغيير هذه الخيارات في أي وقت.', style: TextStyle(color: Colors.black54)),
          ),
        ]),
      ),
    ));
  }

  Widget _accountPage() => CharityAccountPage(cartCount: _cartCount, onOpenCart: _openCart);

  Widget _section() {
    final descriptions = [
      '',
      'كن سببًا في سعادة يتيم. الكفالة ليست مالًا فقط، بل هي رعاية واهتمام ومستقبل مشرق.',
      'نوفر لأبنائنا بيئة تعليمية آمنة ومتكاملة لبناء مستقبلهم.',
      'ساهم في دعم برامج الجمعية عبر وسائل تبرع موثوقة.',
      'تابع آخر الأخبار والأنشطة والمبادرات.',
      'صور وفيديوهات أنشطة المدرسة والجمعية.',
      'جمعية التعاون الخيرية — مدرسة الأيتام وكفالتهم.',
    ];
    return ListView(padding: const EdgeInsets.all(18), children: [
      Container(
        height: 180,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [deepGreen, green]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(child: Icon(_icons[page], size: 85, color: Colors.white)),
      ),
      const SizedBox(height: 18),
      Text(names[page], textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, color: deepGreen, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      Text(descriptions[page], textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.7)),
      const SizedBox(height: 18),
      if (page == 1) ...[
        _feature(Icons.description_outlined, 'تقرير دوري عن حالة اليتيم'),
        _feature(Icons.auto_stories_outlined, 'متابعة تطوره الدراسي'),
        _feature(Icons.shield_outlined, 'خصوصية وأمان بيانات الأطفال'),
        const SizedBox(height: 8),
        _sponsorshipProducts(),
      ] else if (page == 2) ...[
        _feature(Icons.menu_book, 'مناهج دراسية'),
        _feature(Icons.groups, 'أنشطة طلابية'),
        _feature(Icons.school, 'المرافق والمدرسون'),
        _feature(Icons.photo_library, 'الصور والفيديوهات'),
      ] else if (page == 3) ...[
        if (defaultTargetPlatform == TargetPlatform.iOS) ...[
          const _IosDonationInformation(),
        ] else ...[
          FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined),
            label: const Text('تبرع الآن — التبرع السريع'),
          ),
          const SizedBox(height: 16),
          _donationCategories(),
        ],
      ] else if (page == 4) ...[
        _newsFeed(),
      ] else if (page == 6) ...[
        const CharityAboutContent(),
      ] else ...[
        _feature(Icons.info_outline, 'سيظهر المحتوى المعتمد بعد ربط لوحة إدارة الجمعية'),
      ],
    ]);
  }

  Widget _feature(IconData icon, String text) => Card(
    child: ListTile(leading: Icon(icon, color: green), title: Text(text)),
  );
  Widget _disabledAction(String text) => FilledButton(
    onPressed: null, child: Padding(padding: const EdgeInsets.all(10), child: Text(text)),
  );
}

// Informational-only donation section for iOS until the charity's payment
// gateway is configured and the external Safari checkout is verified.
class _IosDonationInformation extends StatelessWidget {
  const _IosDonationInformation();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('برامج التبرعات والمساهمات',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      SizedBox(height: 16),
      Text('تعمل جمعية التعاون الخيرية على دعم الأيتام والتعليم والمبادرات الإنسانية.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.7)),
      SizedBox(height: 12),
      Text('خدمة التبرع الإلكتروني غير متاحة حاليًا عبر تطبيق iPhone. يمكن متابعة أخبار الجمعية وأنشطتها من الأقسام الأخرى.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.7)),
    ],
  );
}

class _CategoryAddField extends StatefulWidget {
  final ValueChanged<String> onAdd;
  const _CategoryAddField({required this.onAdd});

  @override
  State<_CategoryAddField> createState() => _CategoryAddFieldState();
}

class _CategoryAddFieldState extends State<_CategoryAddField> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    widget.onAdd(name);
    _controller.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: TextField(
      controller: _controller,
      maxLength: 50,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(
        labelText: 'اسم التصنيف الجديد',
        hintText: 'مثال: مشاريع الجمعية',
        counterText: '',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    )),
    const SizedBox(width: 8),
    FilledButton.icon(
      onPressed: _submit,
      icon: const Icon(Icons.add),
      label: const Text('إضافة'),
    ),
  ]);
}).hasMatch(value)) return '+964'+value.substring(1);
  if (RegExp(r'^[2-9]\d{9}
  final String content;
  final ValueChanged<String> onLink;
  const _HtmlContent({required this.content, required this.onLink});
  @override
  State<_HtmlContent> createState() => _HtmlContentState();
}
class _HtmlContentState extends State<_HtmlContent> {
  late final WebViewController controller;
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri != null && uri.scheme == 'https' && request.isMainFrame) {
            widget.onLink(request.url);
          }
          return NavigationDecision.prevent;
        },
      ));
    controller.loadHtmlString(
      '<!doctype html><html lang="ar" dir="rtl"><head>'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>body{font-family:sans-serif;font-size:17px;line-height:1.8;'
      'padding:8px;margin:0;overflow-wrap:anywhere;}'
      'img,video,audio,iframe,embed{max-width:100%;}'
      'img{height:auto;}video{height:auto;}audio{width:100%;}'
      'iframe{width:100%;min-height:260px;border:0;}</style></head><body>'
      '${widget.content}'
      '<script>document.querySelectorAll("video,audio").forEach(function(m){'
      'm.setAttribute("controls","controls");m.setAttribute("preload","metadata");'
      '});</script></body></html>',
      baseUrl: 'https://www.aytamaliraq.com/',
    );
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}
class _CheckoutContent extends StatefulWidget {
  final String url;
  final ValueChanged<int> onCartCount;
  final bool allowSiteNavigation;
  final VoidCallback? onPageNotFound;
  const _CheckoutContent({super.key, required this.url, required this.onCartCount, this.allowSiteNavigation = false, this.onPageNotFound});
  @override
  State<_CheckoutContent> createState() => _CheckoutContentState();
}
class _CheckoutContentState extends State<_CheckoutContent> {
  late final WebViewController controller;
  bool _errorReported = false;
  static const _authStorage = FlutterSecureStorage();
  Future<void> _loadCheckoutWithAccount(String destination) async {
    final target = Uri.tryParse(destination);
    if (widget.allowSiteNavigation || target == null || target.scheme != 'https' ||
        !const ['www.aytamaliraq.com', 'aytamaliraq.com'].contains(target.host) ||
        !(target.path.contains('/cart') || target.path.contains('/checkout') ||
          target.queryParameters.containsKey('altaawun_qd'))) {
      await controller.loadRequest(Uri.parse(destination));
      return;
    }
    try {
      final token = await _authStorage.read(key: 'altaawun_token');
      if (token != null && token.isNotEmpty) {
        final response = await http.post(
          Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-app/v1/cart-session'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json', 'Content-Type': 'application/json'},
          body: jsonEncode({'destination': destination}),
        ).timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final payload = jsonDecode(response.body);
          final bridgeUrl = Uri.tryParse((payload['url'] ?? '').toString());
          if (bridgeUrl != null && bridgeUrl.scheme == 'https' &&
              (bridgeUrl.host == 'www.aytamaliraq.com' || bridgeUrl.host == 'aytamaliraq.com')) {
            await controller.loadRequest(bridgeUrl);
            return;
          }
        }
      }
    } catch (_) {
      // Guest checkout remains available when the account bridge is offline.
    }
    await controller.loadRequest(Uri.parse(destination));
  }
  void _reportPageError() {
    if (_errorReported || !widget.allowSiteNavigation) return;
    _errorReported = true;
    widget.onPageNotFound?.call();
  }
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('AltaawunCart', onMessageReceived: (message) {
        final count = int.tryParse(message.message);
        if (count != null && count >= 0 && mounted) widget.onCartCount(count);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (uri == null || uri.scheme != 'https') return NavigationDecision.prevent;
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final initial = Uri.tryParse(widget.url);
          if (initial == null) return NavigationDecision.prevent;
          final host = uri.host.toLowerCase();
          final sameSite = host == 'aytamaliraq.com' || host == 'www.aytamaliraq.com';
          if (!sameSite) {
            // External payment providers may be needed after the user begins checkout.
            final current = await controller.currentUrl();
            final currentPath = Uri.tryParse(current ?? '')?.path.toLowerCase() ?? '';
            final currentUri = Uri.tryParse(current ?? '');
            final isZainCash = host == 'pg-api.zaincash.iq' || host == 'pg-api-uat.zaincash.iq';
            final fromZainCash = currentUri != null &&
                const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(currentUri.host);
            final fromCheckout = currentUri != null &&
                const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
                (currentPath.contains('/checkout') || currentPath.contains('/order-pay'));
            if (isZainCash && (fromCheckout || fromZainCash)) return NavigationDecision.navigate;
            return currentPath.contains('/checkout') || currentPath.contains('/order-pay')
                ? NavigationDecision.navigate : NavigationDecision.prevent;
          }
          final path = uri.path.toLowerCase();
          if (widget.allowSiteNavigation) return NavigationDecision.navigate;
          final originalPath = initial.path.toLowerCase();
          final isOriginal = path == originalPath;
          final isCheckout = path.contains('/checkout') || path.contains('/cart') ||
              path.contains('/order-pay') || path.contains('/order-received') ||
              path.contains('/my-account') || path.contains('/wc-api/');
          final isZainReturn = path == '/wp-json/altaawun-zaincash/v1/redirect' ||
              path == '/wp-json/altaawun-zaincash/v1/redirect/';
          final isAction = isZainReturn ||
              (path == '/' && uri.queryParameters.containsKey('azc_return') && uri.queryParameters.containsKey('azc_key')) ||
              (path == '/' && const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(Uri.tryParse(await controller.currentUrl() ?? '')?.host)) ||
              (uri.queryParameters.containsKey('altaawun_qd') && uri.queryParameters.containsKey('qd_sig')) ||
              uri.queryParameters.containsKey('altaawun_cart_bridge') ||
              uri.queryParameters.containsKey('add-to-cart') ||
              uri.queryParameters.containsKey('wc-ajax') ||
              uri.queryParameters.containsKey('remove_item') ||
              uri.queryParameters.containsKey('undo_item');
          final currentUri = Uri.tryParse(await controller.currentUrl() ?? '');
          final isReturnHome = path == '/' && currentUri != null &&
              const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
              (currentUri.path.startsWith('/wp-json/altaawun-zaincash/v1/redirect') || currentUri.queryParameters.containsKey('azc_return'));
          return isOriginal || isCheckout || isAction || isReturnHome
              ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _reportPageError();
        },
        onHttpError: (error) {
          if (error.response?.statusCode == 404 || error.response?.statusCode == 410) {
            _reportPageError();
          }
        },
        onPageFinished: (url) {
          final uri = Uri.tryParse(url);
          if (uri != null && (uri.host == 'www.aytamaliraq.com' || uri.host == 'aytamaliraq.com')) {
            if (widget.allowSiteNavigation) {
              controller.runJavaScript(_slideDetailDisplayScript);
            } else {
              controller.runJavaScript(_cartWatcherScript);
              controller.runJavaScript(_appCheckoutDisplayScript);
            }
          }
        },
      ))
      ;
    _loadCheckoutWithAccount(widget.url);
  }
  // Remove unrelated site chrome only while the embedded cart/checkout is open.
  // Keep WooCommerce forms, payment gateways, and order details untouched.
  static const _slideDetailDisplayScript = r'''(function(){
    if(document.getElementById('altaawun-slide-detail-style')) return;
    var style=document.createElement('style');
    style.id='altaawun-slide-detail-style';
    style.textContent=[
      'header, footer, nav, aside, #masthead, #colophon, #secondary,',
      '.site-header, .site-footer, .elementor-location-header, .elementor-location-footer,',
      '.main-navigation, .sidebar, .widget-area, .breadcrumbs, .breadcrumb,',
      '.related-posts, .related, .comments-area, #comments, .social-share,',
      '.share-buttons, .footer-widgets, .footer-bottom, .scroll-to-top,',
      '.back-to-top, .site-info {display:none!important;}',
      'body {margin:0!important;padding:0!important;overflow-x:hidden!important;}',
      'main, article, .entry-content, .site-content, .content-area,',
      '.elementor-location-single {max-width:100%!important;width:100%!important;}',
      'img, video, iframe {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _appCheckoutDisplayScript = r'''(function(){
    var path = location.pathname.toLowerCase();
    if (!(path.includes('/cart') || path.includes('/checkout') || path.includes('/order-pay'))) return;
    if (document.getElementById('altaawun-app-checkout-style')) return;
    var style = document.createElement('style');
    style.id = 'altaawun-app-checkout-style';
    style.textContent = [
      'header.site-header, #masthead, .site-header, .elementor-location-header,',
      'footer, footer.site-footer, #colophon, .site-footer, .elementor-location-footer,',
      '#footer, .footer, .footer-area, .footer-main, .footer-bottom, .site-footer-wrap,',
      '.elementor-widget-social-icons, .social-icons, .footer-social,',
      '.site-info, .footer-widgets, .ast-footer-wrap, .site-below-footer-wrap,',
      '.sidebar, #secondary, .widget-area, .related.products, .up-sells,',
      '.woocommerce-breadcrumb, .scroll-to-top, .back-to-top {display:none!important;}',
      'body {overflow-x:hidden!important;}',
      '.site-content, .content-area, main, .woocommerce {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _cartWatcherScript = r'''(function(){
  if(window.__altaawunCartInstalled) return;
  window.__altaawunCartInstalled = true;
  var last = -1, pending;
  function parse(doc){
    var fields = Array.from(doc.querySelectorAll(
      '.woocommerce-cart-form input.qty, .wc-block-cart-items input.wc-block-components-quantity-selector__input, .wc-block-cart-items input[type="number"]'));
    if(fields.length) return fields.reduce(function(sum,el){return sum+(parseInt(el.value,10)||0);},0);
    var empty = doc.querySelector('.cart-empty, .wc-block-cart__empty-cart__title, .wc-block-cart__empty-cart');
    if(empty) return 0;
    var rows = doc.querySelectorAll('.woocommerce-cart-form .cart_item, .wc-block-cart-items__row');
    if(rows.length) return rows.length;
    return null;
  }
  function report(n){
    if(n !== null && n >= 0 && n !== last && window.AltaawunCart){
      last=n; window.AltaawunCart.postMessage(String(n));
    }
  }
  function refresh(){
    clearTimeout(pending);
    pending=setTimeout(function(){
      var current = parse(document);
      if(/\/cart\/?($|[?#])/.test(location.pathname) && current !== null){report(current);return;}
      fetch('/cart/?altaawun_cart_count=1',{credentials:'same-origin',cache:'no-store'})
        .then(function(r){if(!r.ok)throw Error('cart');return r.text();})
        .then(function(html){report(parse(new DOMParser().parseFromString(html,'text/html')));})
        .catch(function(){});
    },600);
  }
  refresh();
  if(window.jQuery){
    window.jQuery(document.body).on('added_to_cart removed_from_cart wc_fragments_refreshed updated_wc_div updated_cart_totals',refresh);
  }
  document.addEventListener('change',function(e){if(e.target.matches('input.qty'))refresh();});
  new MutationObserver(function(m){
    if(m.some(function(x){return x.addedNodes.length || x.removedNodes.length;}))refresh();
  }).observe(document.body,{childList:true,subtree:true});
})();''';
  @override
  void didUpdateWidget(covariant _CheckoutContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _loadCheckoutWithAccount(widget.url);
    }
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _autoEnterTimer;
  bool _entering = false;
  SplashRemoteConfig _splashConfig = const SplashRemoteConfig();
  File? _cachedSplashImage;
  late final DateTime _splashStartedAt;

  @override
  void initState() {
    super.initState();
    _splashStartedAt = DateTime.now();
    // Start immediately with the safe bundled artwork. WordPress changes
    // update the splash screen on next launch (or this launch if fetched fast).
    _rescheduleAutoEnter(_splashConfig.durationMs);
    unawaited(_loadSplashVisualSettings());
  }

  void _rescheduleAutoEnter(int requestedDurationMs) {
    if (!mounted || _entering) return;
    _autoEnterTimer?.cancel();
    final elapsed = DateTime.now().difference(_splashStartedAt).inMilliseconds;
    final remaining = (requestedDurationMs - elapsed).clamp(100, 8000).toInt();
    _autoEnterTimer = Timer(Duration(milliseconds: remaining), _enterApp);
  }

  Future<void> _loadSplashVisualSettings() async {
    try {
      final cached = await SplashRemoteConfig.cached();
      final savedImage = await SplashRemoteConfig.cachedImage();
      if (cached != null && mounted && !_entering) {
        setState(() {
          _splashConfig = cached;
          _cachedSplashImage = savedImage;
        });
        _rescheduleAutoEnter(cached.durationMs);
      }
    } catch (error) {
      debugPrint('Splash cached settings unavailable: $error');
    }
    try {
      // Public read-only configuration, not an authenticated account page.
      // A short timeout means offline users can still enter quickly.
      final fresh = await SplashRemoteConfig.refresh();
      if (fresh != null) {
        final savedImage = await SplashRemoteConfig.cachedImage();
        if (mounted && !_entering) {
          setState(() {
            _splashConfig = fresh;
            _cachedSplashImage = savedImage;
          });
          _rescheduleAutoEnter(fresh.durationMs);
        }
      }
    } catch (error) {
      debugPrint('Splash WordPress settings unavailable: $error');
    }
  }

  Widget _bundledSplash({BoxFit? fit}) => Image.asset(
    'assets/altaawn_school_splash_approved.jpg',
    fit: fit ?? _splashConfig.fit,
    alignment: _splashConfig.alignment,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );

  Widget _currentSplashImage({BoxFit? fit}) {
    final file = _cachedSplashImage;
    if (_splashConfig.imageUrl.isEmpty || file == null) {
      return _bundledSplash(fit: fit);
    }
    // The approved WordPress image lives on the phone. It still appears
    // immediately when the site is down, even after a device restart.
    return Image.file(
      file,
      fit: fit ?? _splashConfig.fit,
      alignment: _splashConfig.alignment,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => _bundledSplash(),
    );
  }

  void _enterApp() {
    if (!mounted || _entering) return;
    _entering = true;
    _autoEnterTimer?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const CharityShell()),
    );
  }

  @override
  void dispose() {
    _autoEnterTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
    child: Scaffold(
      body: LayoutBuilder(builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          // Draw the artwork edge-to-edge. Avoid a second colored startup
          // panel or a safe-area strip above the approved school poster.
          const ColoredBox(color: Colors.white),
          Positioned.fill(
            child: _currentSplashImage(fit: BoxFit.fill),
          ),
        ],
      )),
    ),
  );
}

class _SchoolIllustration extends StatelessWidget {
  const _SchoolIllustration();
  @override
  Widget build(BuildContext context) => Stack(children: [
    Positioned.fill(child: CustomPaint(painter: _SchoolPainter())),
    const Positioned(left: 15, bottom: 22,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 86)),
    const Positioned(right: 8, bottom: 20,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 96)),
    const Positioned(left: 55, right: 55, bottom: 8,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 48),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 52),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 46),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 50),
      ])),
  ]);
}

class _SchoolPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final wall = Paint()..color = const Color(0xFFF0D7AE);
    final outline = Paint()..color = const Color(0xFFCAAC81);
    canvas.drawRect(Rect.fromLTWH(w * .10, h * .20, w * .80, h * .52), wall);
    canvas.drawRect(Rect.fromLTWH(w * .28, h * .11, w * .44, h * .61), wall);
    canvas.drawRect(Rect.fromLTWH(w * .26, h * .10, w * .48, h * .035), outline);
    for (var i = 0; i < 7; i++) {
      final x = w * (.16 + i * .115);
      canvas.drawRect(Rect.fromLTWH(x, h * .33, w * .062, h * .13),
        Paint()..color = const Color(0xFF74B5D0));
    }
    canvas.drawRect(Rect.fromLTWH(w * .44, h * .43, w * .12, h * .29),
      Paint()..color = const Color(0xFF5E8B96));
    canvas.drawRect(Rect.fromLTWH(w * .47, h * .17, w * .06, h * .09),
      Paint()..color = red);
    canvas.drawRect(Rect.fromLTWH(w * .08, h * .71, w * .84, h * .025),
      Paint()..color = const Color(0xFFB9C49C));
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Emblem extends StatelessWidget {
  final double size;
  const _Emblem({this.size = 48});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Image.asset(
      'assets/png_style_emblem_the_same_arabic_logo_arched_em.png',
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.volunteer_activism, size: size * .7, color: red),
    ),
  );
}

class CharityShell extends StatefulWidget {
  const CharityShell({super.key});
  @override
  State<CharityShell> createState() => _CharityShellState();
}

class _CharityShellState extends State<CharityShell> with WidgetsBindingObserver {
  List<Map<String, dynamic>> _appSlides = [];
  int _slideIndex = 0;
  int _slideSeconds = 5;
  bool _slideAutoplay = true;
  Timer? _slideTimer;

  Future<void> _loadAppSlides() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/slides')).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final slides = (data['slides'] as List? ?? []).whereType<Map<String, dynamic>>().where((e) => (e['image'] ?? '').toString().startsWith('https://')).toList();
      if (!mounted) return;
      setState(() {
        _appSlides = slides;
        _slideIndex = 0;
        _slideSeconds = ((data['interval'] as num?)?.toInt() ?? 5).clamp(2, 30);
        _slideAutoplay = data['autoplay'] != false;
      });
      _restartSlideTimer();
    } catch (_) { /* Retain the existing offline banner. */ }
  }

  void _restartSlideTimer() {
    _slideTimer?.cancel();
    if (_appSlides.length < 2 || !_slideAutoplay) return;
    _slideTimer = Timer.periodic(Duration(seconds: _slideSeconds), (_) {
      if (mounted && page == 0) setState(() => _slideIndex = (_slideIndex + 1) % _appSlides.length);
    });
  }

  void _advanceSlide(int direction) {
    if (_appSlides.isEmpty) return;
    setState(() => _slideIndex = (_slideIndex + direction + _appSlides.length) % _appSlides.length);
    _restartSlideTimer();
  }

  Widget _remoteSlider() {
    final slide = _appSlides[_slideIndex];
    final url = (slide['url'] ?? '').toString();
    return Column(children: [
      SizedBox(height: 240, child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(fit: StackFit.expand, children: [
          Image.network(slide['image'].toString(), fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFE7F2EA))),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [Colors.transparent, Color(0xD9004C29)]))),
          Positioned(right: 20, top: 24, left: 80, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((slide['title'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
              Text((slide['subtitle'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 16)),
            ])),
          if (url.startsWith('https://')) Positioned(right: 18, bottom: 16,
            child: FilledButton(onPressed: () => _openSlideUrl(url),
              child: Text((slide['button'] ?? 'المزيد').toString()))),
          if (_appSlides.length > 1) ...[
            Positioned(left: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(-1), icon: const Icon(Icons.chevron_left))),
            Positioned(right: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(1), icon: const Icon(Icons.chevron_right))),
          ],
        ]),
      )),
      if (_appSlides.length > 1) Padding(padding: const EdgeInsets.only(top: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < _appSlides.length; i++)
            Container(margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _slideIndex ? 20 : 7,
              height: 7, decoration: BoxDecoration(color: i == _slideIndex ? green : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(8))),
        ])),
    ]);
  }

  int? _cartCount;
  int _cartRefreshKey = 0;
  String? _fcmToken;
  String _notificationTone = 'managed';
  Map<String, String> _managedTones = {'urgent': 'tone1', 'normal': 'tone10'};
  Future<void> _refreshManagedTones() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/tone-settings')).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      for (final kind in ['urgent', 'normal']) {
        final value = data[kind]?.toString() ?? '';
        if (const ['tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(value)) {
          _managedTones[kind] = value;
        }
      }
    } catch (e) { debugPrint('Managed tones: $e'); }
  }
  bool _notificationVibration = true;
  String _homeTileSize = 'medium';

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    // iOS notifications use APNs foreground presentation.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (_notificationTone == 'managed') await _refreshManagedTones();
    final tone = _notificationTone == 'managed' ? (_managedTones[message.data['type'] == 'urgent' ? 'urgent' : 'normal'] ?? 'default') : _notificationTone;
    final channelId = _notificationChannelPrefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    await _localNotifications.show(
      message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      message.notification?.title ?? 'جمعية التعاون الخيرية',
      message.notification?.body ?? 'لديك إشعار جديد',
      NotificationDetails(android: AndroidNotificationDetails(
        channelId, 'إشعارات الجمعية',
        importance: Importance.high, priority: Priority.high,
        playSound: true,
        sound: tone == 'default' ? null : RawResourceAndroidNotificationSound('altaawun_' + tone),
        enableVibration: _notificationVibration,
      )),
      payload: _notificationDestination(message.data) ??
          (message.data['screen'] == 'message'
            ? 'altaawun_message:${jsonEncode({
                'title': message.data['title'] ?? message.notification?.title ?? '',
                'body': message.data['body'] ?? message.notification?.body ?? '',
              })}'
            : ''),
    );
  }

  Future<void> _syncNotificationToneTopic() async {
    final tone = _notificationTone;
    final prefix = Platform.isAndroid ? 'altaawun_android_tone_' : 'altaawun_tone_';
    final desired = prefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    final messaging = FirebaseMessaging.instance;
    // Remove legacy broadcasts to prevent duplicate notifications.
    await messaging.subscribeToTopic(desired);
    for (final candidate in const ['urgent', 'news', 'soft', 'default', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15', 'managed']) {
      for (final mode in const ['_vibrate', '_silent']) {
        final topic = prefix + candidate + mode;
        if (topic != desired) await messaging.unsubscribeFromTopic(topic);
        if (Platform.isAndroid) {
          await messaging.unsubscribeFromTopic('altaawun_tone_' + candidate + mode);
        }
      }
    }
    await messaging.unsubscribeFromTopic('altaawun_updates');
  }

  Future<void> _restorePushPreferencesAndRegister() async {
    try {
      await _loadNotificationPreferences();
    } catch (error) {
      debugPrint('Push preferences load failed: $error');
    }
    if (mounted) await _setupPush();
  }

  Future<void> _loadNotificationPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      final saved = prefs.getString('notification_tone');
      _notificationTone = const ['managed', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(saved) ? saved! : 'managed';
      _notificationVibration = prefs.getBool('notification_vibration') ?? true;
    });
  }

  Future<void> _showFontPreferences() async {
    String font = selectedAppFont.value;
    String size = selectedAppFontSize.value;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('نوع الخط وحجمه'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final option in const ['Tajawal', 'Cairo', 'Almarai', 'Amiri'])
                RadioListTile<String>(
                  title: Text(option),
                  value: option,
                  groupValue: font,
                  onChanged: (value) => refresh(() => font = value ?? 'Tajawal'),
                ),
              const Divider(),
              const Text('حجم الخط'),
              for (final option in const [('small', 'صغير'), ('medium', 'متوسط'), ('large', 'كبير')])
                RadioListTile<String>(
                  title: Text(option.$2),
                  value: option.$1,
                  groupValue: size,
                  onChanged: (value) => refresh(() => size = value ?? 'medium'),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString('app_font', font);
                await prefs.setString('app_font_size', size);
                selectedAppFont.value = font;
                selectedAppFontSize.value = size;
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNotificationPreferences() async {
    await _refreshManagedTones();
    if (!mounted) return;
    String selected = _notificationTone;
    bool vibration = _notificationVibration;
    final preview = AudioPlayer();
    String? playing;
    try {
      await showDialog<void>(context: context, builder: (dialogContext) =>
        StatefulBuilder(builder: (context, update) => AlertDialog(
          title: const Text('إعدادات الإشعارات'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('استمع إلى النغمة قبل اختيارها وحفظها.'),
            for (final option in const [
              ('managed', 'إعدادات ووردبريس تلقائيًا'),
              ('tone1', '1 — عاجل'),
              ('tone10', '10 — رنين ناعم'),
              ('tone11', '11 — ثلاث نغمات'),
              ('tone12', '12 — رنين زجاجي'),
              ('tone13', '13 — أجراس هادئة'),
              ('tone14', '14 — نغمة إلكترونية'),
              ('tone15', '15 — إشعار راقٍ'),
            ]) Row(children: [
              Expanded(child: RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                title: Text(option.$2, style: const TextStyle(fontSize: 13)),
                value: option.$1, groupValue: selected,
                onChanged: (value) => update(() => selected = value ?? 'managed'),
              )),
              IconButton(
                tooltip: 'استماع',
                icon: const Icon(Icons.play_circle_outline),
                onPressed: () async {
                  await preview.stop();
                  final id = option.$1 == 'managed' ? (_managedTones['normal'] ?? 'tone10') : option.$1;
                  await preview.play(AssetSource('tones/$id.wav'));
                  update(() => playing = option.$1);
                },
              ),
              IconButton(
                tooltip: 'إيقاف',
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: playing == option.$1 ? () async {
                  await preview.stop();
                  update(() => playing = null);
                } : null,
              ),
            ]),
            SwitchListTile(title: const Text('الاهتزاز'), value: vibration,
              onChanged: (value) => update(() => vibration = value)),
            const Text('تُستخدم النغمة المختارة للإشعارات. الاهتزاز في آيفون يخضع لإعدادات النظام.',
              style: TextStyle(fontSize: 12)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('notification_tone', selected);
              await prefs.setBool('notification_vibration', vibration);
              if (!mounted) return;
              setState(() { _notificationTone = selected; _notificationVibration = vibration; });
              try { await _syncNotificationToneTopic(); } catch (e) { debugPrint('Tone topic sync: $e'); }
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            }, child: const Text('حفظ')),
          ],
        )));
    } finally {
      await preview.stop();
      await preview.dispose();
    }
  }

  bool _validNewsUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }

  String? _notificationDestination(Map<String, dynamic> data) {
    for (final key in const ['url', 'link', 'post_url', 'permalink', 'target_url', 'deeplink']) {
      final raw = (data[key] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      final value = raw.startsWith('www.') ? 'https://$raw' : raw;
      if (_validNewsUrl(value)) return value;
    }
    final id = int.tryParse((data['post_id'] ?? data['postId'] ?? data['id'] ?? '').toString());
    if (id != null && id > 0) return 'https://www.aytamaliraq.com/?p=$id';
    return null;
  }

  void _showNotificationMessage(String title, String body) {
    if (!mounted) return;
    final heading = title.trim().isEmpty ? 'إشعار من جمعية التعاون الخيرية' : title.trim();
    final fullBody = body.trim();
    // The dialog must be presented after the app has completed its first
    // frame, including when tapping a notification that cold-started it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(heading, textAlign: TextAlign.right),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .65,
            ),
            child: SingleChildScrollView(
              child: SelectionArea(
                child: Text(
                  fullBody.isEmpty ? 'لديك إشعار جديد من الجمعية.' : fullBody,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 16, height: 1.65),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    });
    // Ensure a frame is requested even when the tap arrives after startup.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _openNotificationData(Map<String, dynamic> data,
      {String? fallbackTitle, String? fallbackBody}) {
    final url = _notificationDestination(data);
    if (url != null) {
      _openNotificationUrl(url);
      return;
    }
    if ((data['screen'] ?? '').toString() == 'message' ||
        (defaultTargetPlatform == TargetPlatform.iOS && (fallbackTitle != null || fallbackBody != null))) {
      _showNotificationMessage(
        (data['title'] ?? fallbackTitle ?? '').toString(),
        (data['body'] ?? fallbackBody ?? '').toString(),
      );
    }
  }

  void _openNotificationNews(RemoteMessage message) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(_openIosNotificationFromInbox(message));
      return;
    }
    _openNotificationData(
      message.data,
      fallbackTitle: message.notification?.title,
      fallbackBody: message.notification?.body,
    );
  }

  Future<void> _openIosNotificationFromInbox(RemoteMessage message) async {
    final data = Map<String, dynamic>.from(message.data);
    final id = (data['notification_id'] ?? '').toString();
    final title = (data['title'] ?? message.notification?.title ?? '').toString().trim();
    final body = (data['body'] ?? message.notification?.body ?? '').toString().trim();
    final tapKey = id.isNotEmpty ? id : '$title|$body';
    final now = DateTime.now();
    if (tapKey == _lastIosTapKey && _lastIosTapAt != null &&
        now.difference(_lastIosTapAt!).inSeconds < 15) return;
    _lastIosTapKey = tapKey;
    _lastIosTapAt = now;
    Map<String, dynamic>? match;
    if (_notificationDestination(data) == null) {
      try {
        final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
          final items = (decoded['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final matches = items.where((item) => id.isNotEmpty
              ? _inboxId(item) == id
              : title.isNotEmpty && body.isNotEmpty &&
                (item['title'] ?? '').toString().trim() == title &&
                (item['body'] ?? '').toString().trim() == body).toList();
          if (matches.length == 1) match = matches.first;
        }
      } catch (error) {
        debugPrint('iOS notification inbox lookup: $error');
      }
    }
    if (!mounted) return;
    final readId = match == null ? id : _inboxId(match);
    if (readId.isNotEmpty) {
      setState(() => _readInbox.add(readId));
      unawaited(_saveInboxState());
    }
    _openNotificationData(match ?? data, fallbackTitle: title, fallbackBody: body);
  }

  bool _isPaymentUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    return path.contains('/cart') || path.contains('/checkout') ||
        path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
  }

  void _openNotificationUrl(String url) {
    if (!_validNewsUrl(url) || !mounted) return;
    // WP posts open in the native detail screen; other HTTPS links in-app.
    unawaited(_openSlideUrl(url));
  }

  // Open a slider destination as its actual content, not the news index.
  // WordPress posts use the native detail view; other site pages stay in-app.
  Future<void> _openSlideUrl(String url) async {
    final input = url.trim();
    final original = Uri.tryParse(input.startsWith('www.') ? 'https://$input' : input);
    if (original == null || !['http', 'https'].contains(original.scheme) ||
        original.host.isEmpty || !mounted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط الشريحة غير صالح. يرجى تصحيحه من إعدادات السلايدر.')));
      return;
    }
    final isCharitySite = ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(original.host.toLowerCase());
    final cleanParams = Map<String, String>.from(original.queryParameters)
      ..remove('preview') ..remove('preview_id') ..remove('preview_nonce');
    final uri = original.replace(scheme: 'https', queryParameters: cleanParams.isEmpty ? null : cleanParams);
    if (defaultTargetPlatform == TargetPlatform.iOS && _isPaymentUrl(uri.toString())) return;
    if (!isCharitySite) {
      setState(() { selectedItem = null; wpSelectedCategory = null; checkoutUrl = uri.toString(); _isSlideDestination = true; });
      return;
    }
    final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    final slug = segments.isEmpty ? '' : segments.last;
    final id = int.tryParse(uri.queryParameters['p'] ?? uri.queryParameters['page_id'] ?? original.queryParameters['preview_id'] ?? '');
    // Resolve legacy /index.php?p=123 and modern permalinks into native content.
    for (final type in const ['posts', 'pages']) {
      try {
        final endpoint = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/$type');
        final target = id != null && id > 0
            ? endpoint.replace(path: '${endpoint.path}/$id', queryParameters: {'_embed': '1'})
            : endpoint.replace(queryParameters: {'slug': slug, '_embed': '1'});
        if (id == null && (slug.isEmpty || slug == 'index.php')) continue;
        final response = await http.get(target).timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final Map<String, dynamic>? item = data is Map
            ? Map<String, dynamic>.from(data)
            : data is List && data.isNotEmpty && data.first is Map
                ? Map<String, dynamic>.from(data.first as Map) : null;
        if (item != null && mounted) {
          _openNewsPost(item);
          return;
        }
      } catch (error) {
        debugPrint('Slider $type lookup: $error');
      }
    }
    if (!mounted) return;
    // Custom WordPress content types may not be exposed by the standard
    // posts/pages endpoints. Show the linked content in a focused in-app view.
    setState(() {
      selectedItem = null;
      wpSelectedCategory = null;
      checkoutUrl = uri.toString();
      _isSlideDestination = true;
    });
  }

  Timer? _nativeTapTimer;
  bool _nativeTapReading = false;
  String _lastIosTapKey = '';
  DateTime? _lastIosTapAt;

  Future<void> _consumeNativeIosTap() async {
    if (!mounted || _nativeTapReading || defaultTargetPlatform != TargetPlatform.iOS) return;
    _nativeTapReading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString('altaawun_native_tap');
      if (raw == null || !mounted) return;
      await prefs.remove('altaawun_native_tap');
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (mounted) await _openIosNotificationFromInbox(RemoteMessage(data: data));
    } catch (error) {
      debugPrint('Native iOS tap: $error');
    } finally {
      _nativeTapReading = false;
    }
  }

  void _consumeIosTap() {
    if (!mounted || _pendingIosTap.value == null) return;
    final message = _pendingIosTap.value!;
    _pendingIosTap.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotificationNews(message);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onLocalNotificationTap() {
    final payload = notificationTapUrl.value;
    if (payload == null || payload.isEmpty) return;
    notificationTapUrl.value = null;
    if (payload.startsWith('altaawun_message:')) {
      try {
        final decoded = jsonDecode(payload.substring('altaawun_message:'.length));
        if (decoded is Map) {
          _showNotificationMessage(
            (decoded['title'] ?? '').toString(),
            (decoded['body'] ?? '').toString(),
          );
          return;
        }
      } catch (error) {
        debugPrint('Invalid notification message payload: $error');
      }
      return;
    }
    _openNotificationUrl(payload);
  }


  List<Map<String, dynamic>> _inbox = [];
  Set<String> _readInbox = {};
  Set<String> _hiddenInbox = {};
  bool _inboxBusy = false;
  String _inboxId(Map<String, dynamic> item) => (item['notification_id'] ?? '').toString();
  int get _unreadInbox => _inbox.where((item) => !_readInbox.contains(_inboxId(item)) && !_hiddenInbox.contains(_inboxId(item))).length;
  Future<void> _refreshInbox() async {
    if (_inboxBusy) return;
    _inboxBusy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _readInbox = (prefs.getStringList('inbox_read_v1') ?? []).toSet();
      _hiddenInbox = (prefs.getStringList('inbox_hidden_v1') ?? []).toSet();
      final cached = prefs.getString('inbox_cache_v1');
      if (cached != null && mounted) {
        setState(() => _inbox = (jsonDecode(cached) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
      }
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final items = (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).where((e) => _inboxId(e).isNotEmpty).toList();
      await prefs.setString('inbox_cache_v1', jsonEncode(items));
      if (mounted) setState(() => _inbox = items);
    } catch (error) {
      debugPrint('Inbox refresh: $error');
    } finally {
      _inboxBusy = false;
    }
  }
  Future<void> _saveInboxState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('inbox_read_v1', _readInbox.toList());
    await prefs.setStringList('inbox_hidden_v1', _hiddenInbox.toList());
  }
  Widget _inboxIcon() => Badge(
    isLabelVisible: _unreadInbox > 0,
    label: Text(_unreadInbox.toString()),
    child: const Icon(Icons.notifications_outlined, color: green),
  );
  Future<void> _showInbox() async {
    await _refreshInbox();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (context, refreshDialog) {
        final items = _inbox.where((e) => !_hiddenInbox.contains(_inboxId(e))).toList();
        return AlertDialog(
          title: const Text('الإشعارات'),
          content: SizedBox(width: 420, height: 420, child: items.isEmpty
            ? const Center(child: Text('لا توجد إشعارات'))
            : ListView.builder(itemCount: items.length, itemBuilder: (_, index) {
                final item = items[index];
                final id = _inboxId(item);
                final read = _readInbox.contains(id);
                final image = (item['image'] ?? '').toString();
                final date = DateTime.tryParse((item['created_at'] ?? '').toString())?.toLocal();
                return ListTile(
                  leading: image.isEmpty ? Icon(read ? Icons.notifications_none : Icons.notifications_active, color: green)
                    : Image.network(image, width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.notifications)),
                  title: Text((item['title'] ?? '').toString(), style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)),
                  subtitle: Text('${item['body'] ?? ''}\n${date?.toString().split('.').first ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () {
                    setState(() => _hiddenInbox.add(id));
                    refreshDialog(() {});
                    unawaited(_saveInboxState());
                  }),
                  onTap: () {
                    setState(() => _readInbox.add(id));
                    unawaited(_saveInboxState());
                    Navigator.of(dialogContext).pop();
                    _openNotificationData(item);
                  },
                );
              })),
          actions: [
            TextButton(onPressed: () {
              setState(() => _readInbox.addAll(items.map(_inboxId)));
              refreshDialog(() {});
              unawaited(_saveInboxState());
            }, child: const Text('تحديد الكل كمقروء')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إغلاق')),
          ],
        );
      },
    ));
  }

  String _pushDiagnostic = 'جاري تسجيل الجهاز للإشعارات';
  bool _pushSetupRunning = false;
  bool _pushListenersRegistered = false;
  bool _pushTopicReady = false;
  Timer? _pushRetryTimer;
  int _pushRetryCount = 0;

  void _schedulePushRetry() {
    if (!mounted || defaultTargetPlatform != TargetPlatform.iOS || _pushRetryCount >= 5) return;
    _pushRetryTimer?.cancel();
    _pushRetryCount++;
    _pushRetryTimer = Timer(Duration(seconds: 15 * _pushRetryCount), () {
      if (mounted) unawaited(_setupPush());
    });
  }

  Future<void> _handleInitialPush(FirebaseMessaging messaging) async {
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openNotificationNews(initial);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    } catch (error) {
      debugPrint('Initial push lookup failed: $error');
    }
  }

  Future<void> _setupPush() async {
    if (_pushSetupRunning) return;
    _pushSetupRunning = true;
    _pushTopicReady = false;
    if (mounted) setState(() => _pushDiagnostic = 'جاري تهيئة Firebase');
    try {
      // A failed Firebase startup must not permanently prevent push setup.
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      debugPrint('Notification authorization: ${permission.authorizationStatus}');
      if (mounted) setState(() => _pushDiagnostic = 'صلاحية الإشعارات: ${permission.authorizationStatus}');
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true, badge: true, sound: true,
        );
      }
      // Register listeners before APNs registration completes.
      if (!_pushListenersRegistered) {
        _pushListenersRegistered = true;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          await _registerEarlyIosTaps();
        } else {
          FirebaseMessaging.onMessageOpenedApp.listen(_openNotificationNews);
          unawaited(_handleInitialPush(messaging));
        }
        messaging.onTokenRefresh.listen((value) {
          if (!mounted) return;
          setState(() => _fcmToken = value);
          unawaited(_syncNotificationToneTopic().catchError((Object error) {
            debugPrint('Push topic refresh failed: $error');
          }));
        });
        FirebaseMessaging.onMessage.listen((message) {
          if (!mounted) return;
          unawaited(_refreshInbox());
          if (defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_showForegroundNotification(message));
          }
          final url = _notificationDestination(message.data);
          final isMessage = (message.data['screen'] ?? '').toString() == 'message';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(message.notification?.title ?? 'إشعار جديد من الجمعية'),
            action: (url == null && !isMessage) ? null : SnackBarAction(
              label: isMessage && url == null ? 'عرض الرسالة' : 'قراءة الخبر',
              onPressed: () => _openNotificationNews(message),
            ),
          ));
        });
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // APNs registration is asynchronous on real iPhones. FCM token/topic
        // calls before the APNs token exists can fail and abort setup.
        String? apnsToken;
        for (var attempt = 0; attempt < 12; attempt++) {
          apnsToken = await messaging.getAPNSToken();
          if (apnsToken != null) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (apnsToken == null) {
          debugPrint('APNs token unavailable; check iOS signing and push entitlement');
          if (mounted) setState(() => _pushDiagnostic = 'تعذر تسجيل APNs. تحقق من اتصال الجهاز وأعد المحاولة.');
          return;
        }
        if (mounted) setState(() => _pushDiagnostic = 'تم تسجيل APNs؛ جاري طلب FCM');
      }
      final token = await messaging.getToken();
      if (mounted) setState(() { _fcmToken = token; _pushDiagnostic = token == null ? 'لم يُصدر Firebase رمز FCM' : 'تم تسجيل الجهاز بنجاح'; });
      if (token != null && token.isNotEmpty) {
        await _syncNotificationToneTopic();
        _pushTopicReady = true;
        _pushRetryCount = 0;
        _pushRetryTimer?.cancel();
      }
      // Foreground/tap/token listeners registered before APNs token retrieval.
    } catch (e) {
      debugPrint('FCM initialization: $e');
      if (mounted) setState(() => _pushDiagnostic = 'فشل تسجيل الإشعارات: $e');
    } finally {
      _pushSetupRunning = false;
      if (!_pushTopicReady) _schedulePushRetry();
    }
  }
  DateTime? _lastCategoryFetch;
  static const _refreshInterval = Duration(hours: 6);
  bool _fetchingCategories = false;
  int page = 0;
  final names = const ['الرئيسية', 'كفالة الأيتام', 'المدرسة والتعليم', 'التبرعات والمساهمات', 'الأخبار والأنشطة', 'الصور والفيديوهات', 'عن الجمعية', 'حسابي'];
  static const _defaultCategoryOrder = [2, 1, 3, 5, 4, 6];
  static const _categoryLabels = {
    2: 'المدرسة والتعليم', 1: 'كفالة الأيتام',
    3: 'التبرعات والمساهمات', 5: 'الصور والفيديوهات',
    4: 'الأخبار والأنشطة', 6: 'عن الجمعية',
  };
  static const _categoryIcons = {
    2: Icons.school, 1: Icons.groups, 3: Icons.volunteer_activism,
    5: Icons.photo_library, 4: Icons.article, 6: Icons.menu_book,
  };
  List<int> categoryOrder = List.of(_defaultCategoryOrder);
  Set<int> hiddenCategories = {};
  Map<int, String> customCategories = {};
  int? customPage;
  List<Map<String, dynamic>> wpCategories = [];
  List<String> wpCategoryOrder = [];
  Set<String> wpHiddenCategories = {};
  Map<String, int> wpCategoryColors = {};
  Map<String, int> wpCategoryTextColors = {};
  Map<String, int> wpCategoryIconColors = {};
  Map<String, dynamic> remoteTileSettings = {};
  static const _remoteIcons = <String, IconData>{'school': Icons.school, 'groups': Icons.groups, 'favorite': Icons.favorite, 'volunteer_activism': Icons.volunteer_activism, 'article': Icons.article, 'photo_library': Icons.photo_library, 'menu_book': Icons.menu_book, 'home': Icons.home, 'campaign': Icons.campaign, 'public': Icons.public, 'local_library': Icons.local_library, 'auto_stories': Icons.auto_stories};
  Map<String,dynamic> _remoteTile(Map<String,dynamic> category) { final value=remoteTileSettings[_wpKey(category)]; return value is Map ? Map<String,dynamic>.from(value) : {}; }
  Color? _remoteColor(dynamic value) { if(value is! String || value.length!=7 || !value.startsWith('#')) return null; final digits=int.tryParse(value.substring(1),radix:16); return digits==null ? null : Color(0xFF000000 | digits); }
  double _remoteSize(dynamic value,double fallback,double min,double max) => value is num ? value.toDouble().clamp(min,max) : fallback;
  Widget _remoteTileIcon(Map<String,dynamic> category,double fallback) {
    final tile=_remoteTile(category); final size=_remoteSize(tile['icon_size'],fallback,24,100);
    final color=Color(wpCategoryIconColors[_wpKey(category)] ?? 0xFF075C39);
    final url=tile['image_url'];
    final fallbackIcon=Icon(_remoteIcons[tile['icon']] ?? _categoryIcon(category['name'].toString()),size:size,color:color);
    if(url is String && url.startsWith('https://')) return Image.network(url,width:size,height:size,fit:BoxFit.contain,errorBuilder:(_,__,___)=>fallbackIcon);
    return fallbackIcon;
  }
  Future<void> _loadRemoteTiles() async {
    try {
      final response=await http.get(Uri.parse('$_site/wp-json/altaawun/v1/tiles')).timeout(const Duration(seconds:12));
      if(response.statusCode!=200)return;
      final decoded=jsonDecode(utf8.decode(response.bodyBytes));
      if(decoded is! Map)return;
      final settings=Map<String,dynamic>.from(decoded);
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString('altaawun_remote_tiles',jsonEncode(settings));
      if(mounted)setState(()=>remoteTileSettings=settings);
    } catch (_) {}
  }
  Future<void> _restoreRemoteTiles() async {
    final prefs=await SharedPreferences.getInstance();
    try {
      final cached=jsonDecode(prefs.getString('altaawun_remote_tiles') ?? '{}');
      if(cached is Map && mounted)setState(()=>remoteTileSettings=Map<String,dynamic>.from(cached));
    } catch (_) {}
    await _loadRemoteTiles();
  }

  static const _textColors = <Color>[
    Color(0xFF111111), Color(0xFF00552F), Color(0xFF9B1C1C),
    Color(0xFF163C8C), Color(0xFF663399), Color(0xFFFFFFFF),
  ];
  static const _tileColors = <Color>[
    Color(0xFFE3F2E9), Color(0xFFCDE7D8), Color(0xFFF8F7F1),
  ];
  Color _tileColor(Map<String, dynamic> category) {
    final custom = wpCategoryColors[_wpKey(category)];
    if (custom != null) return Color(custom);
    final index = _orderedWpCategories.indexOf(category);
    return _tileColors[(index < 0 ? 0 : index) % _tileColors.length];
  }
  String _wpKey(Map<String, dynamic> c) => '${c['type']}:${c['id']}';
  List<Map<String, dynamic>> get _orderedWpCategories {
    final items = [...wpCategories]..sort((a,b) {
      final ai=wpCategoryOrder.indexOf(_wpKey(a));
      final bi=wpCategoryOrder.indexOf(_wpKey(b));
      if(ai<0 && bi<0) return 0;
      if(ai<0) return 1;
      if(bi<0) return -1;
      return ai.compareTo(bi);
    });
    return items.where((c)=>!wpHiddenCategories.contains(_wpKey(c))).toList();
  }
  bool wpLoading = true;
  String? wpError;
  int? wpSelectedCategory;
  String? wpSelectedTitle;
  String wpSelectedType = 'category';
  Map<String, dynamic>? selectedItem;
  String? checkoutUrl;
  bool _isSlideDestination = false;
  bool _quickDonationOpen = false;
  static const String _site = 'https://aytamaliraq.com';

  Future<void> _loadWordPressCategories({bool silent = false}) async {
    if (_fetchingCategories) return;
    if (silent && _lastCategoryFetch != null &&
        DateTime.now().difference(_lastCategoryFetch!) < _refreshInterval) return;
    _fetchingCategories = true;
    if (!silent && mounted) setState(() { wpLoading = true; wpError = null; });
    try {
      final response = await http.get(
        Uri.parse('$_site/wp-json/altaawun/v1/categories'),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['categories'] is! List) {
        throw const FormatException('Invalid categories response');
      }
      final categories = <Map<String, dynamic>>[];
      for (final item in decoded['categories'] as List) {
        if (item is Map && item['id'] is num && item['name'] is String) {
          categories.add({'id': (item['id'] as num).toInt(), 'name': item['name'] as String, 'type': item['type'] == 'product_cat' ? 'product_cat' : 'category'});
        }
      }
      _lastCategoryFetch = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wp_categories_cache', jsonEncode(categories));
      if (!mounted) return;
      setState(() { wpCategories = categories; wpLoading = false; wpError = null; });
    } catch (_) {
      if (!mounted) return;
      if (!silent || wpCategories.isEmpty) {
        setState(() { wpError = 'تعذر تحميل تصنيفات الجمعية. تحقق من الاتصال بالإنترنت وحاول مرة أخرى.'; wpLoading = false; });
      }
    } finally {
      _fetchingCategories = false;
    }
  }

  void _openWordPressCategory(int id, String title, String type) {
    setState(() { selectedItem = null; checkoutUrl = null; wpSelectedCategory = id; wpSelectedTitle = title; wpSelectedType = type; page = 0; customPage = null; });
  }

  String _plainText(String html) => html
      .replaceAll('&amp;#', '&#')
      .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|[0-9]+);?'), (match) {
        final value = match.group(1)!;
        final code = value.startsWith('x')
            ? int.tryParse(value.substring(1), radix: 16)
            : int.tryParse(value);
        if (code == null || code < 32 || code > 0x10FFFF ||
            (code >= 0xD800 && code <= 0xDFFF)) return match.group(0)!;
        return String.fromCharCode(code);
      })
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&nbsp;', ' ');

  Widget _inAppDetails() {
    final item = selectedItem!;
    final isProduct = wpSelectedType == 'product_cat';
    final title = isProduct ? (item['name'] ?? '').toString()
        : _plainText((item['title']?['rendered'] ?? '').toString());
    final content = isProduct ? (item['full_description'] ?? item['description'] ?? '').toString()
        : (item['content']?['rendered'] ?? '').toString();
    final image = isProduct ? (item['image'] ?? '').toString() : _postImage(item);
    final price = (item['price'] ?? '').toString();
    final link = (item['link'] ?? '').toString();
    final uri = Uri.tryParse(link);
    final valid = uri != null && uri.scheme == 'https' &&
        (uri.host == 'aytamaliraq.com' || uri.host == 'www.aytamaliraq.com');
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextButton.icon(onPressed: () => setState(() => selectedItem = null),
        icon: const Icon(Icons.arrow_forward), label: Text(page == 4 && wpSelectedCategory == null ? 'العودة إلى الأخبار' : 'العودة إلى التصنيف')),
      if (image.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(14),
        child: Image.network(image, height: 240, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported, size: 60))),
      const SizedBox(height: 12),
      if (!isProduct) const Padding(padding: EdgeInsets.only(bottom: 10),
        child: Text('تفاصيل الخبر', style: TextStyle(fontSize: 16, color: green, fontWeight: FontWeight.bold))),
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.35)),
      if (price.isNotEmpty && defaultTargetPlatform != TargetPlatform.iOS) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(_plainText(price), style: const TextStyle(fontSize: 19, color: green))),
      if (content.isNotEmpty && isProduct) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_plainText(content), style: const TextStyle(fontSize: 16, height: 1.7))),
      if (content.isNotEmpty && !isProduct) SizedBox(height: MediaQuery.sizeOf(context).height * 0.72, child: _HtmlContent(content: content, onLink: (url) {
        final uri = Uri.tryParse(url);
        if (uri == null || uri.scheme != 'https') return;
        if (uri.host != 'aytamaliraq.com' && uri.host != 'www.aytamaliraq.com') return;
        final path = uri.path.toLowerCase();
        final isDonation = path.contains('/checkout') || path.contains('/cart') ||
            path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
        if (isDonation && defaultTargetPlatform != TargetPlatform.iOS) setState(() => checkoutUrl = url);
      })),
      if (isProduct && defaultTargetPlatform != TargetPlatform.iOS) FilledButton.icon(
        onPressed: valid ? () async {
          final productId = int.tryParse((item['id'] ?? '').toString());
          final productType = (item['type'] ?? 'simple').toString();
          // Simple sponsorships go directly to the cart, not to a full
          // WordPress product page containing unrelated links and products.
          final isSponsorship = RegExp(r'يتيم|يتيمة|أيتام|ايتام|كفال|orphan|sponsor', caseSensitive: false).hasMatch('$title ${wpSelectedTitle ?? ""}');
          int months = 1;
          if (isSponsorship && productId != null && productId > 0 && productType == 'simple') {
            final choice = await showDialog<int>(context: context, builder: (ctx) => SimpleDialog(
              title: const Text('اختر مدة الكفالة'),
              children: [for (final m in [1, 3, 6, 12]) SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, m),
                child: Text(m == 1 ? 'شهر واحد' : m == 12 ? 'سنة كاملة' : '$m أشهر'))],
            ));
            if (choice == null || !mounted) return;
            months = choice;
          }
          final target = productId != null && productId > 0 && productType == 'simple'
              ? 'https://www.aytamaliraq.com/cart/?add-to-cart=$productId&quantity=$months'
              : link;
          setState(() => checkoutUrl = target);
        } : null,
        icon: const Icon(Icons.volunteer_activism_outlined), label: const Text('اختيار الكفالة وإضافتها للسلة')),
    ]);
  }

  Widget _inAppCheckout() => Column(children: [
    TextButton.icon(onPressed: () => setState(() => checkoutUrl = null),
      icon: const Icon(Icons.arrow_forward), label: const Text('العودة إلى التطبيق')),
    Expanded(child: _CheckoutContent(key: ValueKey('$checkoutUrl/$_isSlideDestination'), url: checkoutUrl ?? 'https://www.aytamaliraq.com/cart/', allowSiteNavigation: _isSlideDestination, onPageNotFound: () {
      if (!mounted || !_isSlideDestination) return;
      setState(() { checkoutUrl = null; _isSlideDestination = false; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر العثور على الصفحة أو الخبر')));
    }, onCartCount: (count) {
      if (mounted && _cartCount != count) setState(() => _cartCount = count);
    })),
  ]);

  String _postImage(dynamic post) {
    if (post is! Map) return '';
    final direct = (post['featured_image_url'] ?? '').toString();
    if (direct.isNotEmpty) return direct;
    final embedded = post['_embedded'];
    if (embedded is Map) {
      final media = embedded['wp:featuredmedia'];
      if (media is List && media.isNotEmpty && media.first is Map) {
        final image = (media.first['source_url'] ?? '').toString();
        if (image.isNotEmpty) return image;
      }
    }
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    final match = RegExp(r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)''',
      caseSensitive: false).firstMatch(content);
    final src = (match?.group(1) ?? '').replaceAll('&amp;', '&');
    if (src.isEmpty) {
      final youtube = RegExp(
        r'''(?:youtube\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})''',
        caseSensitive: false).firstMatch(content.replaceAll('&amp;', '&'));
      if (youtube != null) return 'https://img.youtube.com/vi/${youtube.group(1)}/hqdefault.jpg';
    }
    if (src.startsWith('//')) return 'https:$src';
    if (src.startsWith('/')) return '$_site$src';
    return src.startsWith('https://') || src.startsWith('http://') ? src : '';
  }

  bool _postHasVideo(dynamic post) {
    if (post is! Map) return false;
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    return RegExp(r'<video\b|<iframe\b|youtube\.com|youtu\.be|vimeo\.com|\.mp4',
      caseSensitive: false).hasMatch(content);
  }

  String _selectedCategoryImage() {
    for (final category in wpCategories) {
      if (category['id'] == wpSelectedCategory &&
          category['type'] == wpSelectedType) {
        return (category['image'] ?? '').toString();
      }
    }
    return '';
  }

  Widget _wordPressPosts() {
    final id = wpSelectedCategory!;
    final isProducts = wpSelectedType == 'product_cat';
    return FutureBuilder<http.Response>(
      key: ValueKey(id),
      future: http.get(Uri.parse(isProducts
        ? '$_site/wp-json/altaawun/v1/products?category=$id'
        : '$_site/wp-json/wp/v2/posts?categories=$id&per_page=30&_embed=1')).timeout(const Duration(seconds: 15)),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || snapshot.data?.statusCode != 200) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('تعذر تحميل مقالات هذا التصنيف'),
            TextButton(onPressed: () => setState(() {}), child: const Text('إعادة المحاولة')),
            TextButton(onPressed: () => go(0), child: const Text('العودة للرئيسية')),
          ]));
        }
        try {
          final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
          final posts = isProducts ? (decoded['products'] as List) : (decoded as List);
          return ListView(children: [
            ListTile(
              leading: _selectedCategoryImage().isNotEmpty
                  ? ClipRRect(borderRadius: BorderRadius.circular(8),
                      child: Image.network(_selectedCategoryImage(), width: 62,
                        height: 62, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(Icons.folder)))
                  : const Icon(Icons.folder_outlined, color: green),
              title: Text(wpSelectedTitle ?? 'التصنيف',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 21)),
              trailing: IconButton(icon: const Icon(Icons.home), onPressed: () => go(0))),
            if (posts.isEmpty) const Padding(
              padding: EdgeInsets.all(28), child: Center(child: Text('لا توجد مقالات في هذا التصنيف حاليًا'))),
            for (final post in posts) ...[
              InkWell(
                onTap: () => setState(() => selectedItem = Map<String, dynamic>.from(post as Map)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 94, height: 82,
                        child: Stack(children: [
                          Positioned.fill(child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: (isProducts ? (post['image'] ?? '').toString() : _postImage(post)).isNotEmpty
                              ? Image.network(isProducts ? (post['image'] ?? '').toString() : _postImage(post),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined, color: green))
                              : const Icon(Icons.image_outlined, color: green),
                          )),
                          if (!isProducts && _postHasVideo(post))
                            const Positioned(bottom: 4, right: 4,
                              child: Icon(Icons.play_circle_fill, color: Colors.white, size: 26)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isProducts ? (post['name'] ?? '').toString()
                              : _plainText((post['title']?['rendered'] ?? '').toString()),
                            maxLines: 3, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.3)),
                          const SizedBox(height: 7),
                          Text(isProducts ? (post['price'] ?? '').toString()
                              : (wpSelectedTitle ?? 'أخبار'),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          if (!isProducts && (post['date'] ?? '').toString().isNotEmpty)
                            Text((post['date'] ?? '').toString().split('T').first,
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, indent: 14, endIndent: 14),
            ],
          ]);
        } catch (_) {
          return const Center(child: Text('تعذر قراءة بيانات المقالات'));
        }
      },
    );
  }
  String _labelFor(int id) => customCategories[id] ?? _categoryLabels[id] ?? 'تصنيف';

  @override
  void initState() {
    super.initState();
    unawaited(_refreshInbox());
    _loadAppSlides();
    _loadCategorySettings();
    _restoreRemoteTiles();
    // Restore the saved topic preference before subscribing to Firebase topics.
    unawaited(_restorePushPreferencesAndRegister());
    _pendingIosTap.addListener(_consumeIosTap);
    _consumeIosTap();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_consumeNativeIosTap()));
      _nativeTapTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          unawaited(_consumeNativeIosTap());
        }
      });
    }
    notificationTapUrl.addListener(_onLocalNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLocalNotificationTap());
    WidgetsBinding.instance.addObserver(this);
    _loadCachedWordPressCategories();
  }

  Future<void> _loadCachedWordPressCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('wp_categories_cache');
    if (cached != null) {
      try {
        final items = jsonDecode(cached) as List;
        if (mounted) {
          setState(() {
            wpCategories = items.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            wpLoading = false;
          });
        }
      } catch (_) {}
    }
    await _loadWordPressCategories(silent: cached != null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshInbox());
      _loadWordPressCategories(silent: true);
      _loadRemoteTiles();
      // APNs may register after the first startup attempt; retry on resume.
      if (!_pushSetupRunning && (_fcmToken == null || defaultTargetPlatform == TargetPlatform.iOS)) {
        _pushRetryCount = 0;
        unawaited(_setupPush());
      }
    }
  }

  @override
  void dispose() {
    _slideTimer?.cancel();
    _pushRetryTimer?.cancel();
    _nativeTapTimer?.cancel();
    _pendingIosTap.removeListener(_consumeIosTap);
    notificationTapUrl.removeListener(_onLocalNotificationTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    // Reset legacy saved tile overrides once (including former yellow).
    // Subsequent manual customization remains persistent.
    if (!(prefs.getBool('home_palette_nov2026_migrated') ?? false)) {
      await prefs.remove('home_wp_category_colors');
      await prefs.remove('home_wp_category_text_colors');
      await prefs.remove('home_wp_category_icon_colors');
      await prefs.setBool('home_palette_nov2026_migrated', true);
    }
    final savedOrder = prefs.getStringList('home_category_order');
    final savedTileSize = prefs.getString('home_tile_size') ?? 'medium';
    final parsed = savedOrder?.map(int.tryParse).whereType<int>().toList();
    final savedHidden = prefs.getStringList('home_category_hidden') ?? [];
    final savedCustom = prefs.getStringList('home_custom_categories') ?? [];
    final custom = <int, String>{};
    for (final item in savedCustom) {
      final separator = item.indexOf('|');
      if (separator < 0) continue;
      final id = int.tryParse(item.substring(0, separator));
      final name = item.substring(separator + 1).trim();
      if (id != null && id >= 100 && name.isNotEmpty) custom[id] = name;
    }
    if (!mounted) return;
    setState(() {
      _homeTileSize = ['small', 'medium', 'large'].contains(savedTileSize) ? savedTileSize : 'medium';
      wpCategoryOrder = prefs.getStringList('home_wp_category_order') ?? [];
      wpHiddenCategories = (prefs.getStringList('home_wp_category_hidden') ?? []).toSet();
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_colors') ?? '{}') as Map;
        wpCategoryColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_text_colors') ?? '{}') as Map;
        wpCategoryTextColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryTextColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_icon_colors') ?? '{}') as Map;
        wpCategoryIconColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryIconColors = {}; }
      customCategories = custom;
      final valid = {..._defaultCategoryOrder, ...custom.keys};
      if (parsed != null && parsed.toSet().length == parsed.length &&
          parsed.toSet().containsAll(valid) && valid.containsAll(parsed)) {
        categoryOrder = parsed;
      } else {
        categoryOrder = [..._defaultCategoryOrder, ...custom.keys];
      }
      hiddenCategories = savedHidden.map(int.tryParse).whereType<int>()
          .where(valid.contains).toSet();
    });
  }

  Future<void> _saveCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('home_tile_size', _homeTileSize);
    await prefs.setStringList('home_wp_category_order', wpCategoryOrder);
    await prefs.setStringList('home_wp_category_hidden', wpHiddenCategories.toList());
    await prefs.setString('home_wp_category_colors', jsonEncode(wpCategoryColors));
    await prefs.setString('home_wp_category_text_colors', jsonEncode(wpCategoryTextColors));
    await prefs.setString('home_wp_category_icon_colors', jsonEncode(wpCategoryIconColors));
    await prefs.setStringList('home_category_order',
        categoryOrder.map((id) => '$id').toList());
    await prefs.setStringList('home_category_hidden',
        hiddenCategories.map((id) => '$id').toList());
    await prefs.setStringList('home_custom_categories',
        customCategories.entries.map((e) => '${e.key}|${e.value}').toList());
  }

  void _addCategoryInline(String value, StateSetter refreshSheet) {
    final name = value.trim();
    if (name.isEmpty) return;
    final id = customCategories.keys.fold<int>(99, (max, x) => x > max ? x : max) + 1;
    refreshSheet(() {
      customCategories[id] = name;
      categoryOrder.add(id);
    });
    if (mounted) setState(() {});
    _saveCategorySettings();
  }

  void _openCustomCategory(int id) {
    setState(() { customPage = id; page = 0; });
  }

  Future<Color?> _pickCustomColor(Color initial, String title) async {
    HSVColor selected = HSVColor.fromColor(initial);
    return showDialog<Color>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 64,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: selected.toColor(),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
              ),
              const SizedBox(height: 12),
              const Text('درجة اللون'),
              Slider(
                value: selected.hue,
                min: 0, max: 360,
                onChanged: (value) => refresh(() => selected = selected.withHue(value)),
              ),
              const Text('قوة اللون'),
              Slider(
                value: selected.saturation,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withSaturation(value)),
              ),
              const Text('الإضاءة'),
              Slider(
                value: selected.value,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withValue(value)),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected.toColor()),
              child: const Text('حفظ اللون'),
            ),
          ],
        ),
      ),
    );
  }

  void _manageCategories() {
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final items = [...wpCategories]..sort((a,b) {
            final ai=wpCategoryOrder.indexOf(_wpKey(a));
            final bi=wpCategoryOrder.indexOf(_wpKey(b));
            if(ai<0 && bi<0) return 0;
            if(ai<0) return 1;
            if(bi<0) return -1;
            return ai.compareTo(bi);
          });
          return SafeArea(child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .76,
            child: Column(children: [
              const Padding(padding: EdgeInsets.all(12), child: Text(
                'تخصيص الواجهة الرئيسية',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('اختر من تصنيفات WordPress الموجودة فقط، واسحب لتغيير ترتيب ظهورها في الصفحة الرئيسية.')),
              Padding(padding: const EdgeInsets.all(12), child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value:'small',label:Text('صغير')),
                  ButtonSegment(value:'medium',label:Text('متوسط')),
                  ButtonSegment(value:'large',label:Text('كبير')),
                ],
                selected: {_homeTileSize},
                onSelectionChanged: (values) {
                  refreshSheet(() => _homeTileSize = values.first);
                  setState(() {});
                  _saveCategorySettings();
                },
              )),
              Expanded(child: items.isEmpty
                ? const Center(child: Text('لا توجد تصنيفات محمّلة من WordPress. افتح تصنيفات التطبيق لتحديثها.'))
                : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorder: (oldIndex,newIndex) {
                    if(newIndex>oldIndex) newIndex--;
                    final moved=items.removeAt(oldIndex);
                    items.insert(newIndex,moved);
                    refreshSheet(() => wpCategoryOrder=items.map(_wpKey).toList());
                    setState(() {});
                    _saveCategorySettings();
                  },
                  itemBuilder: (context,index) {
                    final item=items[index];
                    final key=_wpKey(item);
                    return ListTile(
                      key: ValueKey(key),
                      leading: ReorderableDragStartListener(
                        index:index, child:const Icon(Icons.drag_handle,color:green)),
                      title: Text(item['name'] as String),
                      subtitle: Text(item['type']=='product_cat'?'تصنيف منتجات':'تصنيف مقالات'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'اختيار لون المربع',
                          icon: Icon(Icons.palette, color: Color(wpCategoryColors[key] ?? 0xFF006633)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryColors[key] ?? 0xFFE3F2E9),
                              'لون خلفية المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الكتابة',
                          icon: Icon(Icons.format_color_text, color: Color(wpCategoryTextColors[key] ?? 0xFF075C39)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryTextColors[key] ?? 0xFF075C39),
                              'لون كتابة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryTextColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الأيقونة',
                          icon: Icon(Icons.auto_awesome, color: Color(wpCategoryIconColors[key] ?? 0xFF00642D)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryIconColors[key] ?? 0xFF00642D),
                              'لون أيقونة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryIconColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        Switch(
                        value: !wpHiddenCategories.contains(key),
                        onChanged: (visible) {
                          refreshSheet(() {
                            if(visible) {wpHiddenCategories.remove(key);}
                            else {wpHiddenCategories.add(key);}
                          });
                          setState(() {});
                          _saveCategorySettings();
                        },
                      ),
                      ]),
                    );
                  },
                )),
              Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                TextButton(onPressed: () {
                  refreshSheet(() {
                    wpCategoryOrder=[];
                    wpHiddenCategories.clear();
                    _homeTileSize='medium';
                    wpCategoryColors.clear();
                    wpCategoryTextColors.clear();
                    wpCategoryIconColors.clear();
                  });
                  setState(() {});
                  _saveCategorySettings();
                }, child: const Text('استعادة الافتراضي')),
                const Spacer(),
                FilledButton(onPressed: () async {
                  await _saveCategorySettings();
                  if(sheetContext.mounted) Navigator.pop(sheetContext);
                }, child: const Text('حفظ')),
              ])),
            ]),
          ));
        },
      ),
    );
  }

  void _openVoiceAssistant() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CharityVoiceAssistant(
        onNavigate: (destination) {
          go(destination);
          Navigator.of(context).pop();
        },
        onOpenPost: (post) {
          _openNewsPost(post);
          Navigator.of(context).pop();
        },
      ),
    ));
  }

  void _openCart() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() { checkoutUrl = 'https://www.aytamaliraq.com/cart/'; _cartRefreshKey++; });
  }

  void _openQuickDonation() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() {
      page = 3;
      customPage = null;
      wpSelectedCategory = null;
      selectedItem = null;
      checkoutUrl = null;
      _isSlideDestination = false;
      _quickDonationOpen = true;
    });
  }

  void _openQuickDonationCheckout(String url) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' ||
        !['aytamaliraq.com', 'www.aytamaliraq.com'].contains(uri.host.toLowerCase()) ||
        !uri.queryParameters.containsKey('altaawun_qd') ||
        !uri.queryParameters.containsKey('qd_sig')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذر فتح رابط الدفع المعتمد من موقع الجمعية.'),
      ));
      return;
    }
    setState(() {
      checkoutUrl = url;
      _isSlideDestination = false;
      _cartRefreshKey++;
    });
  }

  Widget _quickDonationPage() => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      TextButton.icon(
        onPressed: () => go(3),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى التبرعات والمساهمات'),
      ),
      const SizedBox(height: 8),
      AltaawunQuickDonation(onCheckoutUrl: _openQuickDonationCheckout),
    ],
  );

  void go(int value) => setState(() {
    page = value;
    customPage = null;
    wpSelectedCategory = null;
    selectedItem = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    _quickDonationOpen = false;
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    // Only the homepage header uses the approved horizontal arrangement.
    // All other pages retain their original AppBar and the homepage body is unchanged.
    appBar: page == 0 && customPage == null &&
        wpSelectedCategory == null && selectedItem == null &&
        checkoutUrl == null
      ? PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 96,
              decoration: const BoxDecoration(
                color: Colors.white,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LayoutBuilder(builder: (headerContext, constraints) {
                final compact = constraints.maxWidth < 380;
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(children: [
                    _Emblem(size: compact ? 66 : 76),
                    Container(
                      width: 2,
                      height: compact ? 56 : 65,
                      color: const Color(0xFF075C39),
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    Expanded(child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('جمعية التعاون الخيرية',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 14 : 17,
                              fontWeight: FontWeight.w900,
                              height: 1.3,
                            )),
                          const SizedBox(height: 3),
                          Text('نصنع لهم مستقبلًا أفضل',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 10 : 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            )),
                        ],
                      ),
                    )),
                    IconButton(
                      tooltip: 'الإشعارات',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: _inboxIcon(),
                      onPressed: _showInbox,
                    ),
                    // The custom homepage AppBar must also expose the cart.
                    // Previously only the secondary AppBar had this action.
                    if (defaultTargetPlatform != TargetPlatform.iOS)
                      IconButton(
                        tooltip: 'سلة الكفالات والتبرعات',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40, minHeight: 42),
                        onPressed: _openCart,
                        icon: Badge(
                          isLabelVisible: _cartCount != null && _cartCount! > 0,
                          label: Text((_cartCount ?? 0).toString()),
                          child: const Icon(Icons.volunteer_activism_outlined,
                            color: Color(0xFF075C39)),
                        ),
                      ),
                    Builder(builder: (menuContext) => IconButton(
                      tooltip: 'القائمة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: const Icon(Icons.menu,
                        color: Color(0xFF075C39)),
                      onPressed: () => Scaffold.of(menuContext).openDrawer(),
                    )),
                  ]),
                );
              }),
            ),
          ),
        )
      : AppBar(
      toolbarHeight: page == 0 ? 154 : 86,
      backgroundColor: Colors.white,
      foregroundColor: deepGreen,
      leading: Builder(builder: (context) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer())),
      titleSpacing: 0,
      title: page == 0 ? const Column(mainAxisSize: MainAxisSize.min, children: [
        // Keep emblem at its intended size; shrink text only if necessary.
        _Emblem(size: 86),
        SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, child: Text('جمعية التعاون الخيرية',
          maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
        FittedBox(fit: BoxFit.scaleDown, child: Text('مدرسة الأيتام وكفالتهم',
          maxLines: 1, style: TextStyle(fontSize: 12))),
      ]) : Text(names[page], style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      actions: [if (defaultTargetPlatform != TargetPlatform.iOS) IconButton(
        tooltip: 'سلة الكفالات والتبرعات',
        onPressed: _openCart,
        icon: Badge(
          isLabelVisible: _cartCount != null && _cartCount! > 0,
          label: Text((_cartCount ?? 0).toString()),
          child: const Icon(Icons.volunteer_activism_outlined, color: green),
        ),
      ), if (page == 0) IconButton(
        tooltip: 'الإشعارات',
        onPressed: _showInbox,
        icon: _inboxIcon(),
      )],
    ),
    drawer: Drawer(child: SafeArea(child: Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(24), color: green,
        child: const Column(children: [_Emblem(size: 76), SizedBox(height: 12),
          Text('جمعية التعاون الخيرية', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))])),
      ListTile(
        leading: const Icon(Icons.refresh, color: green),
        title: const Text('تصنيفات التطبيق'),
        subtitle: const Text('تُحدّث تلقائيًا من لوحة إدارة الموقع'),
        onTap: () { Navigator.pop(context); go(0); },
      ),
      if (defaultTargetPlatform != TargetPlatform.iOS) ListTile(leading: const Icon(Icons.volunteer_activism_outlined, color: green),
        title: const Text('سلة الكفالات والتبرعات'),
        onTap: () { Navigator.pop(context); _openCart(); }),
      ListTile(
        leading: const Icon(Icons.settings_outlined, color: green),
        title: const Text('الإعدادات'),
        subtitle: const Text('جميع خيارات التطبيق من صفحة حسابي'),
        onTap: () { Navigator.pop(context); go(7); _openAppSettings(); },
      ),
      Expanded(child: ListView(children: [
        for (var i = 0; i < names.length; i++)
          ListTile(
            leading: Icon(_icons[i], color: green), title: Text(names[i]),
            onTap: () { Navigator.pop(context); go(i); },
          ),
      ])),
    ]))),
    body: Stack(children: [
      IndexedStack(index: checkoutUrl == null ||
          (defaultTargetPlatform == TargetPlatform.iOS && !_isSlideDestination) ? 0 : 1, children: [
      selectedItem != null ? _inAppDetails() : wpSelectedCategory != null ? _wordPressPosts() : _quickDonationOpen ? _quickDonationPage() : customPage != null ? _customSection(customPage!) : page == 0 ? _home() : page == 7 ? _accountPage() : _section(),
      if (defaultTargetPlatform != TargetPlatform.iOS || _isSlideDestination)
          _inAppCheckout() else const SizedBox.shrink(),
      ]),
      // Separate same-origin cart reader: initialise the badge when the app starts,
      // even if the customer has not opened the visible WooCommerce checkout.
      if (defaultTargetPlatform != TargetPlatform.iOS) Offstage(
        offstage: true,
        child: SizedBox(width: 1, height: 1,
          child: _CheckoutContent(
            key: ValueKey('cart-reader-$_cartRefreshKey'),
            url: 'https://www.aytamaliraq.com/cart/',
            onCartCount: (count) {
              if (mounted && _cartCount != count) setState(() => _cartCount = count);
            },
          ),
        ),
      ),
    ]),
    bottomNavigationBar: NavigationBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      height: 72,
      selectedIndex: [0, 3, 4, 1, 7].indexOf(page) < 0 ? 0 : [0, 3, 4, 1, 7].indexOf(page),
      onDestinationSelected: (index) => go([0, 3, 4, 1, 7][index]),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
        NavigationDestination(icon: Icon(Icons.favorite_border), label: 'تبرع'),
        NavigationDestination(icon: Icon(Icons.article_outlined), label: 'الأخبار'),
        NavigationDestination(icon: Icon(Icons.volunteer_activism_outlined), label: 'كفالة'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'حسابي'),
      ],
    ),
  );

  static const _icons = [
    Icons.home, Icons.favorite, Icons.school, Icons.volunteer_activism,
    Icons.article, Icons.photo_library, Icons.menu_book, Icons.person_outline,
  ];

  Widget _customSection(int id) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      TextButton.icon(
        onPressed: () => go(0),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى الرئيسية'),
      ),
      const SizedBox(height: 30),
      const Icon(Icons.folder_open, size: 86, color: green),
      const SizedBox(height: 18),
      Text(_labelFor(id), textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      const Text('هذا التصنيف جاهز للعرض. يمكن ربط محتواه لاحقًا بموقع الجمعية.',
          textAlign: TextAlign.center),
    ],
  );

  IconData _categoryIcon(String name) {
    if (RegExp(r'كفال|يتيم|أيتام|ايتام').hasMatch(name)) return Icons.volunteer_activism_outlined;
    if (RegExp(r'مناشد|إنسان').hasMatch(name)) return Icons.favorite_border;
    if (RegExp(r'غذائ|سلة').hasMatch(name)) return Icons.shopping_basket_outlined;
    if (RegExp(r'مدرس|طالب|تعليم').hasMatch(name)) return Icons.school_outlined;
    if (RegExp(r'تبرع|صدقات').hasMatch(name)) return Icons.favorite_outline;
    return Icons.folder_open;
  }

  Widget _home() => ListView(padding: EdgeInsets.zero, children: [
    const SizedBox(height: 12),
    if (_appSlides.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _remoteSlider()) else Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 240, child: Stack(fit: StackFit.expand, children: [
      Image.asset(
        'assets/home_hero.jpg',
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF194B2F), Color(0xFF00642D)]))),
      ),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.centerLeft, end: Alignment.centerRight,
        colors: [Colors.transparent, Color(0xE8004C29)]))),
      Positioned(top: 28, right: 18, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: const [
          Text('بكفالتك\nنمنحهم\nمستقبلًا أفضل',
            style: TextStyle(fontSize: 29, color: Colors.white, fontWeight: FontWeight.w900, height: 1.3)),
        ],
      )),
      Positioned(bottom: 18, right: 18, child: FilledButton.icon(
        onPressed: () => go(1),
        style: FilledButton.styleFrom(backgroundColor: green, side: const BorderSide(color: Colors.white)),
        icon: const Icon(Icons.favorite_border), label: const Text('كفالة يتيم',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
      )),
    ])))),
    if (defaultTargetPlatform != TargetPlatform.iOS)
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined, size: 25),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Text('تبرع الآن', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ),
    Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      GridView.count(
        shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: _homeTileSize == 'small' ? 3 : (_homeTileSize == 'large' ? 1 : 2),
        mainAxisSpacing: 9, crossAxisSpacing: 9,
        mainAxisExtent: _orderedWpCategories.fold<double>(_homeTileSize == 'small' ? 112 : (_homeTileSize == 'large' ? 190 : 160), (height, category) { final value=_remoteSize(_remoteTile(category)['tile_height'],height,90,260); return value>height?value:height; }),
        children: [
          for (final category in _orderedWpCategories)
            Material(
              color: _tileColor(category),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openWordPressCategory(
                    category['id'] as int, category['name'] as String,
                    category['type'] as String),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _remoteTileIcon(category, _homeTileSize == 'small' ? 26 : (_homeTileSize == 'large' ? 46 : 36)),
                  const SizedBox(height: 7),
                  Flexible(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(category['name'] as String,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: _homeTileSize == 'small' ? 11 : (_homeTileSize == 'large' ? 18 : 14), fontWeight: FontWeight.bold, color: Color(wpCategoryTextColors[_wpKey(category)] ?? 0xFF075C39)))),
                  ),
                ]),
              ),
            ),
        ],
      ),
      if (wpLoading)
        const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())
      else if (wpError != null)
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Text(wpError!, textAlign: TextAlign.center),
          TextButton(onPressed: _loadWordPressCategories, child: const Text('إعادة المحاولة')),
        ]))
      else if (wpCategories.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
          child: Text('لم يتم اختيار تصنيفات للتطبيق من لوحة ووردبريس بعد.',
            textAlign: TextAlign.center)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('أحدث الأخبار', style: TextStyle(color: deepGreen, fontSize: 22, fontWeight: FontWeight.w900)),
        TextButton(onPressed: () => go(4), child: const Text('عرض الكل')),
      ]),
      _newsFeed(homePreview: true),
      Center(child: TextButton.icon(onPressed: () => go(4),
        icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأخبار'))),
    ])),
  ]);

  Widget _shortcut(IconData icon, String title, int destination, {Color color = green}) =>
    Material(color: Colors.white, borderRadius: BorderRadius.circular(14),
      child: InkWell(borderRadius: BorderRadius.circular(14), onTap: () => destination >= 100 ? _openCustomCategory(destination) : go(destination),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(height: 9),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ])));

  Widget _sponsorshipProducts() {
    final categories = wpCategories.where((c) =>
      c['type'] == 'product_cat' &&
      RegExp(r'كفال|يتيم|أيتام|ايتام|orphan|sponsor', caseSensitive: false)
        .hasMatch((c['name'] ?? '').toString())).toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(20),
        child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16),
        child: Text('لا يوجد تصنيف كفالات منشور حاليًا', textAlign: TextAlign.center));
    }
    final category = categories.first;
    final id = category['id'] as int;
    final title = (category['name'] ?? 'اكفل يتيمًا').toString();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('الأيتام المتاحون للكفالة',
        style: TextStyle(fontSize: 21, color: deepGreen, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      FutureBuilder<http.Response>(
        future: http.get(Uri.parse('$_site/wp-json/altaawun/v1/products?category=$id'))
          .timeout(const Duration(seconds: 15)),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: Padding(padding: EdgeInsets.all(20),
              child: CircularProgressIndicator()));
          }
          if (snapshot.hasError || snapshot.data?.statusCode != 200) {
            return const Text('تعذر تحميل الأيتام، تحقق من اتصال الإنترنت');
          }
          try {
            final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
            final products = (decoded['products'] as List).whereType<Map>().take(10).toList();
            if (products.isEmpty) return const Text('لا توجد كفالات منشورة حاليًا');
            return Column(children: [
              for (final product in products) Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(padding: const EdgeInsets.all(12), child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text((product['name'] ?? '').toString(), textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (defaultTargetPlatform != TargetPlatform.iOS)
                         Text(_plainText((product['price'] ?? '').toString()),
                           style: const TextStyle(fontSize: 15, color: green)),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () => setState(() {
                          wpSelectedType = 'product_cat';
                          wpSelectedCategory = id;
                          wpSelectedTitle = title;
                          selectedItem = Map<String, dynamic>.from(product);
                          checkoutUrl = null;
                        }),
                        child: Text(defaultTargetPlatform == TargetPlatform.iOS ? 'عرض التفاصيل' : 'اكفل الآن')),
                    ])),
                    const SizedBox(width: 12),
                    ClipRRect(borderRadius: BorderRadius.circular(9),
                      child: (product['image'] ?? '').toString().isNotEmpty
                        ? Image.network((product['image'] ?? '').toString(), width: 100, height: 112,
                            fit: BoxFit.cover, errorBuilder: (_, __, ___) =>
                              const SizedBox(width: 100, child: Icon(Icons.person_outline)))
                        : const SizedBox(width: 100, height: 112,
                            child: Icon(Icons.person_outline, color: green, size: 44))),
                  ]),
                )),
              TextButton.icon(
                onPressed: () => _openWordPressCategory(id, title, 'product_cat'),
                icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأيتام')),
            ]);
          } catch (_) {
            return const Text('تعذر قراءة بيانات الكفالات');
          }
        },
      ),
    ]);
  }

  Widget _donationCategories() {
    final categories = wpCategories.where((c) => c['type'] == 'product_cat').toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return Column(children: [
        const Text('لا توجد حالات تبرع أو كفالة منشورة حاليًا.'),
        TextButton.icon(onPressed: () => _loadWordPressCategories(),
          icon: const Icon(Icons.refresh), label: const Text('تحديث الحالات')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('حالات التبرع والكفالة', style: TextStyle(
        fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      for (final category in categories) Card(
        child: ListTile(
          leading: const Icon(Icons.volunteer_activism, color: green),
          title: Text((category['name'] ?? '').toString()),
          subtitle: const Text('عرض الحالات والتفاصيل'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _openWordPressCategory(
            category['id'] as int, (category['name'] ?? '').toString(), 'product_cat'),
        ),
      ),
      const Padding(padding: EdgeInsets.all(8),
        child: Text('يتم إتمام أي تبرع متاح عبر موقع الجمعية داخل التطبيق، ولا يجمع التطبيق بيانات الدفع مباشرة.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
    ]);
  }

  Future<List<Map<String, dynamic>>>? _newsCache;
  Future<List<Map<String, dynamic>>> _fetchNews() async {
    final uri = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/posts?_embed=1&per_page=50&orderby=date&order=desc');
    final response = await http.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw Exception('تعذر تحميل الأخبار');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) throw Exception('استجابة غير متوقعة');
    return data.whereType<Map<String, dynamic>>().toList();
  }

  void _refreshNews() => setState(() { _newsCache = _fetchNews(); });

  void _openNewsPost(Map<String, dynamic> post) => setState(() {
    page = 4;
    wpSelectedType = 'category';
    wpSelectedCategory = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    selectedItem = Map<String, dynamic>.from(post);
  });

  Widget _newsFeed({bool homePreview = false}) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _newsCache ??= _fetchNews(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Column(children: [
          const Text('تعذر تحميل الأخبار. تحقق من الإنترنت وحاول مجددًا.'),
          TextButton.icon(onPressed: _refreshNews, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
        ]);
      }
      final allPosts = snapshot.data ?? [];
      final posts = homePreview ? allPosts.take(10).toList() : allPosts.take(50).toList();
      if (posts.isEmpty) return const Center(child: Text('لا توجد أخبار منشورة حاليًا'));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!homePreview) Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('آخر ' + posts.length.toString() + ' خبر', textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: deepGreen))),
        for (final post in posts) Column(children: [
          InkWell(
            onTap: () => _openNewsPost(post),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_plainText((post['title']?['rendered'] ?? '').toString()),
                    textAlign: TextAlign.right, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.35)),
                  const SizedBox(height: 7),
                  Text((post['date'] ?? '').toString().split('T').first,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ])),
                const SizedBox(width: 12),
                ClipRRect(borderRadius: BorderRadius.circular(10), child:
                  _postImage(post).isNotEmpty
                    ? Image.network(_postImage(post), width: 92, height: 86, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(width: 92, height: 86,
                          child: Icon(Icons.article_outlined, color: green)))
                    : const SizedBox(width: 92, height: 86,
                        child: Icon(Icons.article_outlined, color: green, size: 35))),
              ]),
            ),
          ),
          const Divider(height: 1),
        ]),
      ]);
    },
  );

  void _openAppSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (settingsContext) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('الإعدادات'),
          backgroundColor: Colors.white,
          foregroundColor: deepGreen,
        ),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('إعدادات التطبيق', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: deepGreen)),
          ),
          ListTile(
            leading: const Icon(Icons.record_voice_over, color: green),
            title: const Text('المساعد الصوتي'),
            subtitle: const Text('التحدث والقراءة والاستماع المستمر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _openVoiceAssistant,
          ),
          ListTile(
            leading: const Icon(Icons.text_fields, color: green),
            title: const Text('الخط وحجم الكتابة'),
            subtitle: const Text('Cairo والخطوط الأخرى'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showFontPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active, color: green),
            title: const Text('الإشعارات والأصوات'),
            subtitle: const Text('النغمات والاهتزاز'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showNotificationPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.refresh, color: green),
            title: const Text('إعادة تسجيل إشعارات الآيفون'),
            subtitle: Text(_pushDiagnostic),
            trailing: const Icon(Icons.chevron_left),
            onTap: _setupPush,
          ),
          ListTile(
            leading: const Icon(Icons.copy_all_outlined, color: green),
            title: const Text('نسخ رمز اختبار الإشعارات (FCM)'),
            subtitle: const Text('لإرسال إشعار تجريبي لهذا الجهاز من Firebase'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              try {
                String? token = _fcmToken;
                if (token == null || token.isEmpty) {
                  if (defaultTargetPlatform == TargetPlatform.iOS) {
                    final apns = await FirebaseMessaging.instance.getAPNSToken();
                    if (apns == null) {
                      if (settingsContext.mounted) {
                        ScaffoldMessenger.of(settingsContext).showSnackBar(
                          const SnackBar(content: Text('رمز APNs غير جاهز. افتح التطبيق وانتظر قليلًا ثم حاول مجددًا.')),
                        );
                      }
                      return;
                    }
                  }
                  token = await FirebaseMessaging.instance.getToken();
                }
                if (token == null || token.isEmpty) {
                  throw StateError('FCM token unavailable');
                }
                await Clipboard.setData(ClipboardData(text: token));
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    const SnackBar(content: Text('تم نسخ رمز FCM. الصقه في Firebase > Test on device. لا تشاركه علنًا.')),
                  );
                }
              } catch (error) {
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    SnackBar(content: Text('تعذر الحصول على رمز FCM: $error')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.dashboard_customize, color: green),
            title: const Text('تخصيص الصفحة الرئيسية'),
            subtitle: const Text('ترتيب الأقسام وحجم المربعات وإخفاؤها'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _manageCategories,
          ),
          ListTile(
            leading: const Icon(Icons.system_update_alt, color: green),
            title: const Text('التحقق من تحديث التطبيق'),
            subtitle: const Text('البحث عن أحدث إصدار متاح في المتجر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => AppUpdateService.checkForUpdates(settingsContext, manual: true),
          ),
          const Divider(),
          FutureBuilder(
            future: AppUpdateService.installedVersion(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              final version = info == null ? '—' : info.version;
              final build = info == null ? '—' : info.buildNumber;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(children: [
                  Text('الإصدار: $version   |   رقم البناء: $build',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54)),
                  const SizedBox(height: 6),
                  const Text('By Saheb Altaai',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: green, fontWeight: FontWeight.w600)),
                ]),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('يمكن تغيير هذه الخيارات في أي وقت.', style: TextStyle(color: Colors.black54)),
          ),
        ]),
      ),
    ));
  }

  Widget _accountPage() => CharityAccountPage(cartCount: _cartCount, onOpenCart: _openCart);

  Widget _section() {
    final descriptions = [
      '',
      'كن سببًا في سعادة يتيم. الكفالة ليست مالًا فقط، بل هي رعاية واهتمام ومستقبل مشرق.',
      'نوفر لأبنائنا بيئة تعليمية آمنة ومتكاملة لبناء مستقبلهم.',
      'ساهم في دعم برامج الجمعية عبر وسائل تبرع موثوقة.',
      'تابع آخر الأخبار والأنشطة والمبادرات.',
      'صور وفيديوهات أنشطة المدرسة والجمعية.',
      'جمعية التعاون الخيرية — مدرسة الأيتام وكفالتهم.',
    ];
    return ListView(padding: const EdgeInsets.all(18), children: [
      Container(
        height: 180,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [deepGreen, green]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(child: Icon(_icons[page], size: 85, color: Colors.white)),
      ),
      const SizedBox(height: 18),
      Text(names[page], textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, color: deepGreen, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      Text(descriptions[page], textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.7)),
      const SizedBox(height: 18),
      if (page == 1) ...[
        _feature(Icons.description_outlined, 'تقرير دوري عن حالة اليتيم'),
        _feature(Icons.auto_stories_outlined, 'متابعة تطوره الدراسي'),
        _feature(Icons.shield_outlined, 'خصوصية وأمان بيانات الأطفال'),
        const SizedBox(height: 8),
        _sponsorshipProducts(),
      ] else if (page == 2) ...[
        _feature(Icons.menu_book, 'مناهج دراسية'),
        _feature(Icons.groups, 'أنشطة طلابية'),
        _feature(Icons.school, 'المرافق والمدرسون'),
        _feature(Icons.photo_library, 'الصور والفيديوهات'),
      ] else if (page == 3) ...[
        if (defaultTargetPlatform == TargetPlatform.iOS) ...[
          const _IosDonationInformation(),
        ] else ...[
          FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined),
            label: const Text('تبرع الآن — التبرع السريع'),
          ),
          const SizedBox(height: 16),
          _donationCategories(),
        ],
      ] else if (page == 4) ...[
        _newsFeed(),
      ] else if (page == 6) ...[
        const CharityAboutContent(),
      ] else ...[
        _feature(Icons.info_outline, 'سيظهر المحتوى المعتمد بعد ربط لوحة إدارة الجمعية'),
      ],
    ]);
  }

  Widget _feature(IconData icon, String text) => Card(
    child: ListTile(leading: Icon(icon, color: green), title: Text(text)),
  );
  Widget _disabledAction(String text) => FilledButton(
    onPressed: null, child: Padding(padding: const EdgeInsets.all(10), child: Text(text)),
  );
}

// Informational-only donation section for iOS until the charity's payment
// gateway is configured and the external Safari checkout is verified.
class _IosDonationInformation extends StatelessWidget {
  const _IosDonationInformation();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('برامج التبرعات والمساهمات',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      SizedBox(height: 16),
      Text('تعمل جمعية التعاون الخيرية على دعم الأيتام والتعليم والمبادرات الإنسانية.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.7)),
      SizedBox(height: 12),
      Text('خدمة التبرع الإلكتروني غير متاحة حاليًا عبر تطبيق iPhone. يمكن متابعة أخبار الجمعية وأنشطتها من الأقسام الأخرى.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.7)),
    ],
  );
}

class _CategoryAddField extends StatefulWidget {
  final ValueChanged<String> onAdd;
  const _CategoryAddField({required this.onAdd});

  @override
  State<_CategoryAddField> createState() => _CategoryAddFieldState();
}

class _CategoryAddFieldState extends State<_CategoryAddField> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    widget.onAdd(name);
    _controller.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: TextField(
      controller: _controller,
      maxLength: 50,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(
        labelText: 'اسم التصنيف الجديد',
        hintText: 'مثال: مشاريع الجمعية',
        counterText: '',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    )),
    const SizedBox(width: 8),
    FilledButton.icon(
      onPressed: _submit,
      icon: const Icon(Icons.add),
      label: const Text('إضافة'),
    ),
  ]);
}).hasMatch(value)) return '+1'+value;
  return null;
}

Future<void> _showDetailPhone(BuildContext context, String raw) async {
  final number = _internationalPhone(raw);
  if (number == null) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.all(16), child: Text(raw, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 22))),
      ListTile(leading: const Icon(Icons.phone, color: green), title: const Text('اتصال هاتفي'), onTap: () => Navigator.pop(sheet, 'call')),
      ListTile(leading: const Icon(Icons.chat, color: green), title: const Text('مراسلة عبر واتساب'), onTap: () => Navigator.pop(sheet, 'whatsapp')),
      ListTile(leading: const Icon(Icons.copy, color: green), title: const Text('نسخ رقم الهاتف'), onTap: () => Navigator.pop(sheet, 'copy')),
      ListTile(title: const Text('إلغاء'), onTap: () => Navigator.pop(sheet)),
    ])),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'copy') {
    await Clipboard.setData(ClipboardData(text: raw));
    return;
  }
  final uri = choice == 'call' ? Uri(scheme: 'tel', path: number) : Uri.https('wa.me', '/'+number.substring(1));
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح تطبيق التواصل')));
}

class _DetailText extends StatelessWidget {
  final String content;
  const _DetailText(this.content);
  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    int offset = 0;
    for (final match in _detailPhonePattern.allMatches(content)) {
      spans.add(TextSpan(text: content.substring(offset, match.start)));
      final raw = match.group(0)!;
      spans.add(WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic,
        child: InkWell(onTap: () => _showDetailPhone(context, raw),
          child: Text(raw, textDirection: TextDirection.ltr, style: GoogleFonts.cairo(fontSize: 17, color: green, decoration: TextDecoration.underline)))));
      offset = match.end;
    }
    spans.add(TextSpan(text: content.substring(offset)));
    return Text.rich(TextSpan(children: spans), textDirection: TextDirection.rtl, textAlign: TextAlign.right,
      style: GoogleFonts.cairo(fontSize: 17, height: 1.65, fontWeight: FontWeight.w400, color: Colors.black87));
  }
}

class _HtmlContent extends StatefulWidget {
  final String content;
  final ValueChanged<String> onLink;
  const _HtmlContent({required this.content, required this.onLink});
  @override
  State<_HtmlContent> createState() => _HtmlContentState();
}
class _HtmlContentState extends State<_HtmlContent> {
  late final WebViewController controller;
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri != null && uri.scheme == 'https' && request.isMainFrame) {
            widget.onLink(request.url);
          }
          return NavigationDecision.prevent;
        },
      ));
    controller.loadHtmlString(
      '<!doctype html><html lang="ar" dir="rtl"><head>'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>body{font-family:sans-serif;font-size:17px;line-height:1.8;'
      'padding:8px;margin:0;overflow-wrap:anywhere;}'
      'img,video,audio,iframe,embed{max-width:100%;}'
      'img{height:auto;}video{height:auto;}audio{width:100%;}'
      'iframe{width:100%;min-height:260px;border:0;}</style></head><body>'
      '${widget.content}'
      '<script>document.querySelectorAll("video,audio").forEach(function(m){'
      'm.setAttribute("controls","controls");m.setAttribute("preload","metadata");'
      '});</script></body></html>',
      baseUrl: 'https://www.aytamaliraq.com/',
    );
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}
class _CheckoutContent extends StatefulWidget {
  final String url;
  final ValueChanged<int> onCartCount;
  final bool allowSiteNavigation;
  final VoidCallback? onPageNotFound;
  const _CheckoutContent({super.key, required this.url, required this.onCartCount, this.allowSiteNavigation = false, this.onPageNotFound});
  @override
  State<_CheckoutContent> createState() => _CheckoutContentState();
}
class _CheckoutContentState extends State<_CheckoutContent> {
  late final WebViewController controller;
  bool _errorReported = false;
  static const _authStorage = FlutterSecureStorage();
  Future<void> _loadCheckoutWithAccount(String destination) async {
    final target = Uri.tryParse(destination);
    if (widget.allowSiteNavigation || target == null || target.scheme != 'https' ||
        !const ['www.aytamaliraq.com', 'aytamaliraq.com'].contains(target.host) ||
        !(target.path.contains('/cart') || target.path.contains('/checkout') ||
          target.queryParameters.containsKey('altaawun_qd'))) {
      await controller.loadRequest(Uri.parse(destination));
      return;
    }
    try {
      final token = await _authStorage.read(key: 'altaawun_token');
      if (token != null && token.isNotEmpty) {
        final response = await http.post(
          Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-app/v1/cart-session'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json', 'Content-Type': 'application/json'},
          body: jsonEncode({'destination': destination}),
        ).timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final payload = jsonDecode(response.body);
          final bridgeUrl = Uri.tryParse((payload['url'] ?? '').toString());
          if (bridgeUrl != null && bridgeUrl.scheme == 'https' &&
              (bridgeUrl.host == 'www.aytamaliraq.com' || bridgeUrl.host == 'aytamaliraq.com')) {
            await controller.loadRequest(bridgeUrl);
            return;
          }
        }
      }
    } catch (_) {
      // Guest checkout remains available when the account bridge is offline.
    }
    await controller.loadRequest(Uri.parse(destination));
  }
  void _reportPageError() {
    if (_errorReported || !widget.allowSiteNavigation) return;
    _errorReported = true;
    widget.onPageNotFound?.call();
  }
  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('AltaawunCart', onMessageReceived: (message) {
        final count = int.tryParse(message.message);
        if (count != null && count >= 0 && mounted) widget.onCartCount(count);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (uri == null || uri.scheme != 'https') return NavigationDecision.prevent;
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final initial = Uri.tryParse(widget.url);
          if (initial == null) return NavigationDecision.prevent;
          final host = uri.host.toLowerCase();
          final sameSite = host == 'aytamaliraq.com' || host == 'www.aytamaliraq.com';
          if (!sameSite) {
            // External payment providers may be needed after the user begins checkout.
            final current = await controller.currentUrl();
            final currentPath = Uri.tryParse(current ?? '')?.path.toLowerCase() ?? '';
            final currentUri = Uri.tryParse(current ?? '');
            final isZainCash = host == 'pg-api.zaincash.iq' || host == 'pg-api-uat.zaincash.iq';
            final fromZainCash = currentUri != null &&
                const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(currentUri.host);
            final fromCheckout = currentUri != null &&
                const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
                (currentPath.contains('/checkout') || currentPath.contains('/order-pay'));
            if (isZainCash && (fromCheckout || fromZainCash)) return NavigationDecision.navigate;
            return currentPath.contains('/checkout') || currentPath.contains('/order-pay')
                ? NavigationDecision.navigate : NavigationDecision.prevent;
          }
          final path = uri.path.toLowerCase();
          if (widget.allowSiteNavigation) return NavigationDecision.navigate;
          final originalPath = initial.path.toLowerCase();
          final isOriginal = path == originalPath;
          final isCheckout = path.contains('/checkout') || path.contains('/cart') ||
              path.contains('/order-pay') || path.contains('/order-received') ||
              path.contains('/my-account') || path.contains('/wc-api/');
          final isZainReturn = path == '/wp-json/altaawun-zaincash/v1/redirect' ||
              path == '/wp-json/altaawun-zaincash/v1/redirect/';
          final isAction = isZainReturn ||
              (path == '/' && uri.queryParameters.containsKey('azc_return') && uri.queryParameters.containsKey('azc_key')) ||
              (path == '/' && const ['pg-api.zaincash.iq', 'pg-api-uat.zaincash.iq'].contains(Uri.tryParse(await controller.currentUrl() ?? '')?.host)) ||
              (uri.queryParameters.containsKey('altaawun_qd') && uri.queryParameters.containsKey('qd_sig')) ||
              uri.queryParameters.containsKey('altaawun_cart_bridge') ||
              uri.queryParameters.containsKey('add-to-cart') ||
              uri.queryParameters.containsKey('wc-ajax') ||
              uri.queryParameters.containsKey('remove_item') ||
              uri.queryParameters.containsKey('undo_item');
          final currentUri = Uri.tryParse(await controller.currentUrl() ?? '');
          final isReturnHome = path == '/' && currentUri != null &&
              const ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(currentUri.host) &&
              (currentUri.path.startsWith('/wp-json/altaawun-zaincash/v1/redirect') || currentUri.queryParameters.containsKey('azc_return'));
          return isOriginal || isCheckout || isAction || isReturnHome
              ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _reportPageError();
        },
        onHttpError: (error) {
          if (error.response?.statusCode == 404 || error.response?.statusCode == 410) {
            _reportPageError();
          }
        },
        onPageFinished: (url) {
          final uri = Uri.tryParse(url);
          if (uri != null && (uri.host == 'www.aytamaliraq.com' || uri.host == 'aytamaliraq.com')) {
            if (widget.allowSiteNavigation) {
              controller.runJavaScript(_slideDetailDisplayScript);
            } else {
              controller.runJavaScript(_cartWatcherScript);
              controller.runJavaScript(_appCheckoutDisplayScript);
            }
          }
        },
      ))
      ;
    _loadCheckoutWithAccount(widget.url);
  }
  // Remove unrelated site chrome only while the embedded cart/checkout is open.
  // Keep WooCommerce forms, payment gateways, and order details untouched.
  static const _slideDetailDisplayScript = r'''(function(){
    if(document.getElementById('altaawun-slide-detail-style')) return;
    var style=document.createElement('style');
    style.id='altaawun-slide-detail-style';
    style.textContent=[
      'header, footer, nav, aside, #masthead, #colophon, #secondary,',
      '.site-header, .site-footer, .elementor-location-header, .elementor-location-footer,',
      '.main-navigation, .sidebar, .widget-area, .breadcrumbs, .breadcrumb,',
      '.related-posts, .related, .comments-area, #comments, .social-share,',
      '.share-buttons, .footer-widgets, .footer-bottom, .scroll-to-top,',
      '.back-to-top, .site-info {display:none!important;}',
      'body {margin:0!important;padding:0!important;overflow-x:hidden!important;}',
      'main, article, .entry-content, .site-content, .content-area,',
      '.elementor-location-single {max-width:100%!important;width:100%!important;}',
      'img, video, iframe {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _appCheckoutDisplayScript = r'''(function(){
    var path = location.pathname.toLowerCase();
    if (!(path.includes('/cart') || path.includes('/checkout') || path.includes('/order-pay'))) return;
    if (document.getElementById('altaawun-app-checkout-style')) return;
    var style = document.createElement('style');
    style.id = 'altaawun-app-checkout-style';
    style.textContent = [
      'header.site-header, #masthead, .site-header, .elementor-location-header,',
      'footer, footer.site-footer, #colophon, .site-footer, .elementor-location-footer,',
      '#footer, .footer, .footer-area, .footer-main, .footer-bottom, .site-footer-wrap,',
      '.elementor-widget-social-icons, .social-icons, .footer-social,',
      '.site-info, .footer-widgets, .ast-footer-wrap, .site-below-footer-wrap,',
      '.sidebar, #secondary, .widget-area, .related.products, .up-sells,',
      '.woocommerce-breadcrumb, .scroll-to-top, .back-to-top {display:none!important;}',
      'body {overflow-x:hidden!important;}',
      '.site-content, .content-area, main, .woocommerce {max-width:100%!important;}'
    ].join(' ');
    document.head.appendChild(style);
  })();''';

  static const _cartWatcherScript = r'''(function(){
  if(window.__altaawunCartInstalled) return;
  window.__altaawunCartInstalled = true;
  var last = -1, pending;
  function parse(doc){
    var fields = Array.from(doc.querySelectorAll(
      '.woocommerce-cart-form input.qty, .wc-block-cart-items input.wc-block-components-quantity-selector__input, .wc-block-cart-items input[type="number"]'));
    if(fields.length) return fields.reduce(function(sum,el){return sum+(parseInt(el.value,10)||0);},0);
    var empty = doc.querySelector('.cart-empty, .wc-block-cart__empty-cart__title, .wc-block-cart__empty-cart');
    if(empty) return 0;
    var rows = doc.querySelectorAll('.woocommerce-cart-form .cart_item, .wc-block-cart-items__row');
    if(rows.length) return rows.length;
    return null;
  }
  function report(n){
    if(n !== null && n >= 0 && n !== last && window.AltaawunCart){
      last=n; window.AltaawunCart.postMessage(String(n));
    }
  }
  function refresh(){
    clearTimeout(pending);
    pending=setTimeout(function(){
      var current = parse(document);
      if(/\/cart\/?($|[?#])/.test(location.pathname) && current !== null){report(current);return;}
      fetch('/cart/?altaawun_cart_count=1',{credentials:'same-origin',cache:'no-store'})
        .then(function(r){if(!r.ok)throw Error('cart');return r.text();})
        .then(function(html){report(parse(new DOMParser().parseFromString(html,'text/html')));})
        .catch(function(){});
    },600);
  }
  refresh();
  if(window.jQuery){
    window.jQuery(document.body).on('added_to_cart removed_from_cart wc_fragments_refreshed updated_wc_div updated_cart_totals',refresh);
  }
  document.addEventListener('change',function(e){if(e.target.matches('input.qty'))refresh();});
  new MutationObserver(function(m){
    if(m.some(function(x){return x.addedNodes.length || x.removedNodes.length;}))refresh();
  }).observe(document.body,{childList:true,subtree:true});
})();''';
  @override
  void didUpdateWidget(covariant _CheckoutContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _loadCheckoutWithAccount(widget.url);
    }
  }
  @override
  Widget build(BuildContext context) => WebViewWidget(controller: controller);
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _autoEnterTimer;
  bool _entering = false;
  SplashRemoteConfig _splashConfig = const SplashRemoteConfig();
  File? _cachedSplashImage;
  late final DateTime _splashStartedAt;

  @override
  void initState() {
    super.initState();
    _splashStartedAt = DateTime.now();
    // Start immediately with the safe bundled artwork. WordPress changes
    // update the splash screen on next launch (or this launch if fetched fast).
    _rescheduleAutoEnter(_splashConfig.durationMs);
    unawaited(_loadSplashVisualSettings());
  }

  void _rescheduleAutoEnter(int requestedDurationMs) {
    if (!mounted || _entering) return;
    _autoEnterTimer?.cancel();
    final elapsed = DateTime.now().difference(_splashStartedAt).inMilliseconds;
    final remaining = (requestedDurationMs - elapsed).clamp(100, 8000).toInt();
    _autoEnterTimer = Timer(Duration(milliseconds: remaining), _enterApp);
  }

  Future<void> _loadSplashVisualSettings() async {
    try {
      final cached = await SplashRemoteConfig.cached();
      final savedImage = await SplashRemoteConfig.cachedImage();
      if (cached != null && mounted && !_entering) {
        setState(() {
          _splashConfig = cached;
          _cachedSplashImage = savedImage;
        });
        _rescheduleAutoEnter(cached.durationMs);
      }
    } catch (error) {
      debugPrint('Splash cached settings unavailable: $error');
    }
    try {
      // Public read-only configuration, not an authenticated account page.
      // A short timeout means offline users can still enter quickly.
      final fresh = await SplashRemoteConfig.refresh();
      if (fresh != null) {
        final savedImage = await SplashRemoteConfig.cachedImage();
        if (mounted && !_entering) {
          setState(() {
            _splashConfig = fresh;
            _cachedSplashImage = savedImage;
          });
          _rescheduleAutoEnter(fresh.durationMs);
        }
      }
    } catch (error) {
      debugPrint('Splash WordPress settings unavailable: $error');
    }
  }

  Widget _bundledSplash({BoxFit? fit}) => Image.asset(
    'assets/altaawn_school_splash_approved.jpg',
    fit: fit ?? _splashConfig.fit,
    alignment: _splashConfig.alignment,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );

  Widget _currentSplashImage({BoxFit? fit}) {
    final file = _cachedSplashImage;
    if (_splashConfig.imageUrl.isEmpty || file == null) {
      return _bundledSplash(fit: fit);
    }
    // The approved WordPress image lives on the phone. It still appears
    // immediately when the site is down, even after a device restart.
    return Image.file(
      file,
      fit: fit ?? _splashConfig.fit,
      alignment: _splashConfig.alignment,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => _bundledSplash(),
    );
  }

  void _enterApp() {
    if (!mounted || _entering) return;
    _entering = true;
    _autoEnterTimer?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const CharityShell()),
    );
  }

  @override
  void dispose() {
    _autoEnterTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
    child: Scaffold(
      body: LayoutBuilder(builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          // Draw the artwork edge-to-edge. Avoid a second colored startup
          // panel or a safe-area strip above the approved school poster.
          const ColoredBox(color: Colors.white),
          Positioned.fill(
            child: _currentSplashImage(fit: BoxFit.fill),
          ),
        ],
      )),
    ),
  );
}

class _SchoolIllustration extends StatelessWidget {
  const _SchoolIllustration();
  @override
  Widget build(BuildContext context) => Stack(children: [
    Positioned.fill(child: CustomPaint(painter: _SchoolPainter())),
    const Positioned(left: 15, bottom: 22,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 86)),
    const Positioned(right: 8, bottom: 20,
      child: Icon(Icons.park, color: Color(0xFF318D45), size: 96)),
    const Positioned(left: 55, right: 55, bottom: 8,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 48),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 52),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 46),
        Icon(Icons.backpack, color: Color(0xFF194A75), size: 50),
      ])),
  ]);
}

class _SchoolPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final wall = Paint()..color = const Color(0xFFF0D7AE);
    final outline = Paint()..color = const Color(0xFFCAAC81);
    canvas.drawRect(Rect.fromLTWH(w * .10, h * .20, w * .80, h * .52), wall);
    canvas.drawRect(Rect.fromLTWH(w * .28, h * .11, w * .44, h * .61), wall);
    canvas.drawRect(Rect.fromLTWH(w * .26, h * .10, w * .48, h * .035), outline);
    for (var i = 0; i < 7; i++) {
      final x = w * (.16 + i * .115);
      canvas.drawRect(Rect.fromLTWH(x, h * .33, w * .062, h * .13),
        Paint()..color = const Color(0xFF74B5D0));
    }
    canvas.drawRect(Rect.fromLTWH(w * .44, h * .43, w * .12, h * .29),
      Paint()..color = const Color(0xFF5E8B96));
    canvas.drawRect(Rect.fromLTWH(w * .47, h * .17, w * .06, h * .09),
      Paint()..color = red);
    canvas.drawRect(Rect.fromLTWH(w * .08, h * .71, w * .84, h * .025),
      Paint()..color = const Color(0xFFB9C49C));
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Emblem extends StatelessWidget {
  final double size;
  const _Emblem({this.size = 48});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Image.asset(
      'assets/png_style_emblem_the_same_arabic_logo_arched_em.png',
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.volunteer_activism, size: size * .7, color: red),
    ),
  );
}

class CharityShell extends StatefulWidget {
  const CharityShell({super.key});
  @override
  State<CharityShell> createState() => _CharityShellState();
}

class _CharityShellState extends State<CharityShell> with WidgetsBindingObserver {
  List<Map<String, dynamic>> _appSlides = [];
  int _slideIndex = 0;
  int _slideSeconds = 5;
  bool _slideAutoplay = true;
  Timer? _slideTimer;

  Future<void> _loadAppSlides() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/slides')).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final slides = (data['slides'] as List? ?? []).whereType<Map<String, dynamic>>().where((e) => (e['image'] ?? '').toString().startsWith('https://')).toList();
      if (!mounted) return;
      setState(() {
        _appSlides = slides;
        _slideIndex = 0;
        _slideSeconds = ((data['interval'] as num?)?.toInt() ?? 5).clamp(2, 30);
        _slideAutoplay = data['autoplay'] != false;
      });
      _restartSlideTimer();
    } catch (_) { /* Retain the existing offline banner. */ }
  }

  void _restartSlideTimer() {
    _slideTimer?.cancel();
    if (_appSlides.length < 2 || !_slideAutoplay) return;
    _slideTimer = Timer.periodic(Duration(seconds: _slideSeconds), (_) {
      if (mounted && page == 0) setState(() => _slideIndex = (_slideIndex + 1) % _appSlides.length);
    });
  }

  void _advanceSlide(int direction) {
    if (_appSlides.isEmpty) return;
    setState(() => _slideIndex = (_slideIndex + direction + _appSlides.length) % _appSlides.length);
    _restartSlideTimer();
  }

  Widget _remoteSlider() {
    final slide = _appSlides[_slideIndex];
    final url = (slide['url'] ?? '').toString();
    return Column(children: [
      SizedBox(height: 240, child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(fit: StackFit.expand, children: [
          Image.network(slide['image'].toString(), fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFE7F2EA))),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [Colors.transparent, Color(0xD9004C29)]))),
          Positioned(right: 20, top: 24, left: 80, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((slide['title'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
              Text((slide['subtitle'] ?? '').toString(), maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 16)),
            ])),
          if (url.startsWith('https://')) Positioned(right: 18, bottom: 16,
            child: FilledButton(onPressed: () => _openSlideUrl(url),
              child: Text((slide['button'] ?? 'المزيد').toString()))),
          if (_appSlides.length > 1) ...[
            Positioned(left: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(-1), icon: const Icon(Icons.chevron_left))),
            Positioned(right: 4, top: 85, child: IconButton.filledTonal(
              onPressed: () => _advanceSlide(1), icon: const Icon(Icons.chevron_right))),
          ],
        ]),
      )),
      if (_appSlides.length > 1) Padding(padding: const EdgeInsets.only(top: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < _appSlides.length; i++)
            Container(margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _slideIndex ? 20 : 7,
              height: 7, decoration: BoxDecoration(color: i == _slideIndex ? green : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(8))),
        ])),
    ]);
  }

  int? _cartCount;
  int _cartRefreshKey = 0;
  String? _fcmToken;
  String _notificationTone = 'managed';
  Map<String, String> _managedTones = {'urgent': 'tone1', 'normal': 'tone10'};
  Future<void> _refreshManagedTones() async {
    try {
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/tone-settings')).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      for (final kind in ['urgent', 'normal']) {
        final value = data[kind]?.toString() ?? '';
        if (const ['tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(value)) {
          _managedTones[kind] = value;
        }
      }
    } catch (e) { debugPrint('Managed tones: $e'); }
  }
  bool _notificationVibration = true;
  String _homeTileSize = 'medium';

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    // iOS notifications use APNs foreground presentation.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (_notificationTone == 'managed') await _refreshManagedTones();
    final tone = _notificationTone == 'managed' ? (_managedTones[message.data['type'] == 'urgent' ? 'urgent' : 'normal'] ?? 'default') : _notificationTone;
    final channelId = _notificationChannelPrefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    await _localNotifications.show(
      message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      message.notification?.title ?? 'جمعية التعاون الخيرية',
      message.notification?.body ?? 'لديك إشعار جديد',
      NotificationDetails(android: AndroidNotificationDetails(
        channelId, 'إشعارات الجمعية',
        importance: Importance.high, priority: Priority.high,
        playSound: true,
        sound: tone == 'default' ? null : RawResourceAndroidNotificationSound('altaawun_' + tone),
        enableVibration: _notificationVibration,
      )),
      payload: _notificationDestination(message.data) ??
          (message.data['screen'] == 'message'
            ? 'altaawun_message:${jsonEncode({
                'title': message.data['title'] ?? message.notification?.title ?? '',
                'body': message.data['body'] ?? message.notification?.body ?? '',
              })}'
            : ''),
    );
  }

  Future<void> _syncNotificationToneTopic() async {
    final tone = _notificationTone;
    final prefix = Platform.isAndroid ? 'altaawun_android_tone_' : 'altaawun_tone_';
    final desired = prefix + tone + (_notificationVibration ? '_vibrate' : '_silent');
    final messaging = FirebaseMessaging.instance;
    // Remove legacy broadcasts to prevent duplicate notifications.
    await messaging.subscribeToTopic(desired);
    for (final candidate in const ['urgent', 'news', 'soft', 'default', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15', 'managed']) {
      for (final mode in const ['_vibrate', '_silent']) {
        final topic = prefix + candidate + mode;
        if (topic != desired) await messaging.unsubscribeFromTopic(topic);
        if (Platform.isAndroid) {
          await messaging.unsubscribeFromTopic('altaawun_tone_' + candidate + mode);
        }
      }
    }
    await messaging.unsubscribeFromTopic('altaawun_updates');
  }

  Future<void> _restorePushPreferencesAndRegister() async {
    try {
      await _loadNotificationPreferences();
    } catch (error) {
      debugPrint('Push preferences load failed: $error');
    }
    if (mounted) await _setupPush();
  }

  Future<void> _loadNotificationPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      final saved = prefs.getString('notification_tone');
      _notificationTone = const ['managed', 'tone1', 'tone10', 'tone11', 'tone12', 'tone13', 'tone14', 'tone15'].contains(saved) ? saved! : 'managed';
      _notificationVibration = prefs.getBool('notification_vibration') ?? true;
    });
  }

  Future<void> _showFontPreferences() async {
    String font = selectedAppFont.value;
    String size = selectedAppFontSize.value;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('نوع الخط وحجمه'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final option in const ['Tajawal', 'Cairo', 'Almarai', 'Amiri'])
                RadioListTile<String>(
                  title: Text(option),
                  value: option,
                  groupValue: font,
                  onChanged: (value) => refresh(() => font = value ?? 'Tajawal'),
                ),
              const Divider(),
              const Text('حجم الخط'),
              for (final option in const [('small', 'صغير'), ('medium', 'متوسط'), ('large', 'كبير')])
                RadioListTile<String>(
                  title: Text(option.$2),
                  value: option.$1,
                  groupValue: size,
                  onChanged: (value) => refresh(() => size = value ?? 'medium'),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString('app_font', font);
                await prefs.setString('app_font_size', size);
                selectedAppFont.value = font;
                selectedAppFontSize.value = size;
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNotificationPreferences() async {
    await _refreshManagedTones();
    if (!mounted) return;
    String selected = _notificationTone;
    bool vibration = _notificationVibration;
    final preview = AudioPlayer();
    String? playing;
    try {
      await showDialog<void>(context: context, builder: (dialogContext) =>
        StatefulBuilder(builder: (context, update) => AlertDialog(
          title: const Text('إعدادات الإشعارات'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('استمع إلى النغمة قبل اختيارها وحفظها.'),
            for (final option in const [
              ('managed', 'إعدادات ووردبريس تلقائيًا'),
              ('tone1', '1 — عاجل'),
              ('tone10', '10 — رنين ناعم'),
              ('tone11', '11 — ثلاث نغمات'),
              ('tone12', '12 — رنين زجاجي'),
              ('tone13', '13 — أجراس هادئة'),
              ('tone14', '14 — نغمة إلكترونية'),
              ('tone15', '15 — إشعار راقٍ'),
            ]) Row(children: [
              Expanded(child: RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                title: Text(option.$2, style: const TextStyle(fontSize: 13)),
                value: option.$1, groupValue: selected,
                onChanged: (value) => update(() => selected = value ?? 'managed'),
              )),
              IconButton(
                tooltip: 'استماع',
                icon: const Icon(Icons.play_circle_outline),
                onPressed: () async {
                  await preview.stop();
                  final id = option.$1 == 'managed' ? (_managedTones['normal'] ?? 'tone10') : option.$1;
                  await preview.play(AssetSource('tones/$id.wav'));
                  update(() => playing = option.$1);
                },
              ),
              IconButton(
                tooltip: 'إيقاف',
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: playing == option.$1 ? () async {
                  await preview.stop();
                  update(() => playing = null);
                } : null,
              ),
            ]),
            SwitchListTile(title: const Text('الاهتزاز'), value: vibration,
              onChanged: (value) => update(() => vibration = value)),
            const Text('تُستخدم النغمة المختارة للإشعارات. الاهتزاز في آيفون يخضع لإعدادات النظام.',
              style: TextStyle(fontSize: 12)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('notification_tone', selected);
              await prefs.setBool('notification_vibration', vibration);
              if (!mounted) return;
              setState(() { _notificationTone = selected; _notificationVibration = vibration; });
              try { await _syncNotificationToneTopic(); } catch (e) { debugPrint('Tone topic sync: $e'); }
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            }, child: const Text('حفظ')),
          ],
        )));
    } finally {
      await preview.stop();
      await preview.dispose();
    }
  }

  bool _validNewsUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }

  String? _notificationDestination(Map<String, dynamic> data) {
    for (final key in const ['url', 'link', 'post_url', 'permalink', 'target_url', 'deeplink']) {
      final raw = (data[key] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      final value = raw.startsWith('www.') ? 'https://$raw' : raw;
      if (_validNewsUrl(value)) return value;
    }
    final id = int.tryParse((data['post_id'] ?? data['postId'] ?? data['id'] ?? '').toString());
    if (id != null && id > 0) return 'https://www.aytamaliraq.com/?p=$id';
    return null;
  }

  void _showNotificationMessage(String title, String body) {
    if (!mounted) return;
    final heading = title.trim().isEmpty ? 'إشعار من جمعية التعاون الخيرية' : title.trim();
    final fullBody = body.trim();
    // The dialog must be presented after the app has completed its first
    // frame, including when tapping a notification that cold-started it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(heading, textAlign: TextAlign.right),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .65,
            ),
            child: SingleChildScrollView(
              child: SelectionArea(
                child: Text(
                  fullBody.isEmpty ? 'لديك إشعار جديد من الجمعية.' : fullBody,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 16, height: 1.65),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    });
    // Ensure a frame is requested even when the tap arrives after startup.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _openNotificationData(Map<String, dynamic> data,
      {String? fallbackTitle, String? fallbackBody}) {
    final url = _notificationDestination(data);
    if (url != null) {
      _openNotificationUrl(url);
      return;
    }
    if ((data['screen'] ?? '').toString() == 'message' ||
        (defaultTargetPlatform == TargetPlatform.iOS && (fallbackTitle != null || fallbackBody != null))) {
      _showNotificationMessage(
        (data['title'] ?? fallbackTitle ?? '').toString(),
        (data['body'] ?? fallbackBody ?? '').toString(),
      );
    }
  }

  void _openNotificationNews(RemoteMessage message) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(_openIosNotificationFromInbox(message));
      return;
    }
    _openNotificationData(
      message.data,
      fallbackTitle: message.notification?.title,
      fallbackBody: message.notification?.body,
    );
  }

  Future<void> _openIosNotificationFromInbox(RemoteMessage message) async {
    final data = Map<String, dynamic>.from(message.data);
    final id = (data['notification_id'] ?? '').toString();
    final title = (data['title'] ?? message.notification?.title ?? '').toString().trim();
    final body = (data['body'] ?? message.notification?.body ?? '').toString().trim();
    final tapKey = id.isNotEmpty ? id : '$title|$body';
    final now = DateTime.now();
    if (tapKey == _lastIosTapKey && _lastIosTapAt != null &&
        now.difference(_lastIosTapAt!).inSeconds < 15) return;
    _lastIosTapKey = tapKey;
    _lastIosTapAt = now;
    Map<String, dynamic>? match;
    if (_notificationDestination(data) == null) {
      try {
        final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
          final items = (decoded['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final matches = items.where((item) => id.isNotEmpty
              ? _inboxId(item) == id
              : title.isNotEmpty && body.isNotEmpty &&
                (item['title'] ?? '').toString().trim() == title &&
                (item['body'] ?? '').toString().trim() == body).toList();
          if (matches.length == 1) match = matches.first;
        }
      } catch (error) {
        debugPrint('iOS notification inbox lookup: $error');
      }
    }
    if (!mounted) return;
    final readId = match == null ? id : _inboxId(match);
    if (readId.isNotEmpty) {
      setState(() => _readInbox.add(readId));
      unawaited(_saveInboxState());
    }
    _openNotificationData(match ?? data, fallbackTitle: title, fallbackBody: body);
  }

  bool _isPaymentUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    return path.contains('/cart') || path.contains('/checkout') ||
        path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
  }

  void _openNotificationUrl(String url) {
    if (!_validNewsUrl(url) || !mounted) return;
    // WP posts open in the native detail screen; other HTTPS links in-app.
    unawaited(_openSlideUrl(url));
  }

  // Open a slider destination as its actual content, not the news index.
  // WordPress posts use the native detail view; other site pages stay in-app.
  Future<void> _openSlideUrl(String url) async {
    final input = url.trim();
    final original = Uri.tryParse(input.startsWith('www.') ? 'https://$input' : input);
    if (original == null || !['http', 'https'].contains(original.scheme) ||
        original.host.isEmpty || !mounted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط الشريحة غير صالح. يرجى تصحيحه من إعدادات السلايدر.')));
      return;
    }
    final isCharitySite = ['aytamaliraq.com', 'www.aytamaliraq.com'].contains(original.host.toLowerCase());
    final cleanParams = Map<String, String>.from(original.queryParameters)
      ..remove('preview') ..remove('preview_id') ..remove('preview_nonce');
    final uri = original.replace(scheme: 'https', queryParameters: cleanParams.isEmpty ? null : cleanParams);
    if (defaultTargetPlatform == TargetPlatform.iOS && _isPaymentUrl(uri.toString())) return;
    if (!isCharitySite) {
      setState(() { selectedItem = null; wpSelectedCategory = null; checkoutUrl = uri.toString(); _isSlideDestination = true; });
      return;
    }
    final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    final slug = segments.isEmpty ? '' : segments.last;
    final id = int.tryParse(uri.queryParameters['p'] ?? uri.queryParameters['page_id'] ?? original.queryParameters['preview_id'] ?? '');
    // Resolve legacy /index.php?p=123 and modern permalinks into native content.
    for (final type in const ['posts', 'pages']) {
      try {
        final endpoint = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/$type');
        final target = id != null && id > 0
            ? endpoint.replace(path: '${endpoint.path}/$id', queryParameters: {'_embed': '1'})
            : endpoint.replace(queryParameters: {'slug': slug, '_embed': '1'});
        if (id == null && (slug.isEmpty || slug == 'index.php')) continue;
        final response = await http.get(target).timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final Map<String, dynamic>? item = data is Map
            ? Map<String, dynamic>.from(data)
            : data is List && data.isNotEmpty && data.first is Map
                ? Map<String, dynamic>.from(data.first as Map) : null;
        if (item != null && mounted) {
          _openNewsPost(item);
          return;
        }
      } catch (error) {
        debugPrint('Slider $type lookup: $error');
      }
    }
    if (!mounted) return;
    // Custom WordPress content types may not be exposed by the standard
    // posts/pages endpoints. Show the linked content in a focused in-app view.
    setState(() {
      selectedItem = null;
      wpSelectedCategory = null;
      checkoutUrl = uri.toString();
      _isSlideDestination = true;
    });
  }

  Timer? _nativeTapTimer;
  bool _nativeTapReading = false;
  String _lastIosTapKey = '';
  DateTime? _lastIosTapAt;

  Future<void> _consumeNativeIosTap() async {
    if (!mounted || _nativeTapReading || defaultTargetPlatform != TargetPlatform.iOS) return;
    _nativeTapReading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString('altaawun_native_tap');
      if (raw == null || !mounted) return;
      await prefs.remove('altaawun_native_tap');
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (mounted) await _openIosNotificationFromInbox(RemoteMessage(data: data));
    } catch (error) {
      debugPrint('Native iOS tap: $error');
    } finally {
      _nativeTapReading = false;
    }
  }

  void _consumeIosTap() {
    if (!mounted || _pendingIosTap.value == null) return;
    final message = _pendingIosTap.value!;
    _pendingIosTap.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotificationNews(message);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onLocalNotificationTap() {
    final payload = notificationTapUrl.value;
    if (payload == null || payload.isEmpty) return;
    notificationTapUrl.value = null;
    if (payload.startsWith('altaawun_message:')) {
      try {
        final decoded = jsonDecode(payload.substring('altaawun_message:'.length));
        if (decoded is Map) {
          _showNotificationMessage(
            (decoded['title'] ?? '').toString(),
            (decoded['body'] ?? '').toString(),
          );
          return;
        }
      } catch (error) {
        debugPrint('Invalid notification message payload: $error');
      }
      return;
    }
    _openNotificationUrl(payload);
  }


  List<Map<String, dynamic>> _inbox = [];
  Set<String> _readInbox = {};
  Set<String> _hiddenInbox = {};
  bool _inboxBusy = false;
  String _inboxId(Map<String, dynamic> item) => (item['notification_id'] ?? '').toString();
  int get _unreadInbox => _inbox.where((item) => !_readInbox.contains(_inboxId(item)) && !_hiddenInbox.contains(_inboxId(item))).length;
  Future<void> _refreshInbox() async {
    if (_inboxBusy) return;
    _inboxBusy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _readInbox = (prefs.getStringList('inbox_read_v1') ?? []).toSet();
      _hiddenInbox = (prefs.getStringList('inbox_hidden_v1') ?? []).toSet();
      final cached = prefs.getString('inbox_cache_v1');
      if (cached != null && mounted) {
        setState(() => _inbox = (jsonDecode(cached) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
      }
      final response = await http.get(Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun/v1/notifications?per_page=100')).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final items = (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).where((e) => _inboxId(e).isNotEmpty).toList();
      await prefs.setString('inbox_cache_v1', jsonEncode(items));
      if (mounted) setState(() => _inbox = items);
    } catch (error) {
      debugPrint('Inbox refresh: $error');
    } finally {
      _inboxBusy = false;
    }
  }
  Future<void> _saveInboxState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('inbox_read_v1', _readInbox.toList());
    await prefs.setStringList('inbox_hidden_v1', _hiddenInbox.toList());
  }
  Widget _inboxIcon() => Badge(
    isLabelVisible: _unreadInbox > 0,
    label: Text(_unreadInbox.toString()),
    child: const Icon(Icons.notifications_outlined, color: green),
  );
  Future<void> _showInbox() async {
    await _refreshInbox();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (context, refreshDialog) {
        final items = _inbox.where((e) => !_hiddenInbox.contains(_inboxId(e))).toList();
        return AlertDialog(
          title: const Text('الإشعارات'),
          content: SizedBox(width: 420, height: 420, child: items.isEmpty
            ? const Center(child: Text('لا توجد إشعارات'))
            : ListView.builder(itemCount: items.length, itemBuilder: (_, index) {
                final item = items[index];
                final id = _inboxId(item);
                final read = _readInbox.contains(id);
                final image = (item['image'] ?? '').toString();
                final date = DateTime.tryParse((item['created_at'] ?? '').toString())?.toLocal();
                return ListTile(
                  leading: image.isEmpty ? Icon(read ? Icons.notifications_none : Icons.notifications_active, color: green)
                    : Image.network(image, width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.notifications)),
                  title: Text((item['title'] ?? '').toString(), style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)),
                  subtitle: Text('${item['body'] ?? ''}\n${date?.toString().split('.').first ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () {
                    setState(() => _hiddenInbox.add(id));
                    refreshDialog(() {});
                    unawaited(_saveInboxState());
                  }),
                  onTap: () {
                    setState(() => _readInbox.add(id));
                    unawaited(_saveInboxState());
                    Navigator.of(dialogContext).pop();
                    _openNotificationData(item);
                  },
                );
              })),
          actions: [
            TextButton(onPressed: () {
              setState(() => _readInbox.addAll(items.map(_inboxId)));
              refreshDialog(() {});
              unawaited(_saveInboxState());
            }, child: const Text('تحديد الكل كمقروء')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إغلاق')),
          ],
        );
      },
    ));
  }

  String _pushDiagnostic = 'جاري تسجيل الجهاز للإشعارات';
  bool _pushSetupRunning = false;
  bool _pushListenersRegistered = false;
  bool _pushTopicReady = false;
  Timer? _pushRetryTimer;
  int _pushRetryCount = 0;

  void _schedulePushRetry() {
    if (!mounted || defaultTargetPlatform != TargetPlatform.iOS || _pushRetryCount >= 5) return;
    _pushRetryTimer?.cancel();
    _pushRetryCount++;
    _pushRetryTimer = Timer(Duration(seconds: 15 * _pushRetryCount), () {
      if (mounted) unawaited(_setupPush());
    });
  }

  Future<void> _handleInitialPush(FirebaseMessaging messaging) async {
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openNotificationNews(initial);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    } catch (error) {
      debugPrint('Initial push lookup failed: $error');
    }
  }

  Future<void> _setupPush() async {
    if (_pushSetupRunning) return;
    _pushSetupRunning = true;
    _pushTopicReady = false;
    if (mounted) setState(() => _pushDiagnostic = 'جاري تهيئة Firebase');
    try {
      // A failed Firebase startup must not permanently prevent push setup.
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      debugPrint('Notification authorization: ${permission.authorizationStatus}');
      if (mounted) setState(() => _pushDiagnostic = 'صلاحية الإشعارات: ${permission.authorizationStatus}');
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true, badge: true, sound: true,
        );
      }
      // Register listeners before APNs registration completes.
      if (!_pushListenersRegistered) {
        _pushListenersRegistered = true;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          await _registerEarlyIosTaps();
        } else {
          FirebaseMessaging.onMessageOpenedApp.listen(_openNotificationNews);
          unawaited(_handleInitialPush(messaging));
        }
        messaging.onTokenRefresh.listen((value) {
          if (!mounted) return;
          setState(() => _fcmToken = value);
          unawaited(_syncNotificationToneTopic().catchError((Object error) {
            debugPrint('Push topic refresh failed: $error');
          }));
        });
        FirebaseMessaging.onMessage.listen((message) {
          if (!mounted) return;
          unawaited(_refreshInbox());
          if (defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_showForegroundNotification(message));
          }
          final url = _notificationDestination(message.data);
          final isMessage = (message.data['screen'] ?? '').toString() == 'message';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(message.notification?.title ?? 'إشعار جديد من الجمعية'),
            action: (url == null && !isMessage) ? null : SnackBarAction(
              label: isMessage && url == null ? 'عرض الرسالة' : 'قراءة الخبر',
              onPressed: () => _openNotificationNews(message),
            ),
          ));
        });
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // APNs registration is asynchronous on real iPhones. FCM token/topic
        // calls before the APNs token exists can fail and abort setup.
        String? apnsToken;
        for (var attempt = 0; attempt < 12; attempt++) {
          apnsToken = await messaging.getAPNSToken();
          if (apnsToken != null) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (apnsToken == null) {
          debugPrint('APNs token unavailable; check iOS signing and push entitlement');
          if (mounted) setState(() => _pushDiagnostic = 'تعذر تسجيل APNs. تحقق من اتصال الجهاز وأعد المحاولة.');
          return;
        }
        if (mounted) setState(() => _pushDiagnostic = 'تم تسجيل APNs؛ جاري طلب FCM');
      }
      final token = await messaging.getToken();
      if (mounted) setState(() { _fcmToken = token; _pushDiagnostic = token == null ? 'لم يُصدر Firebase رمز FCM' : 'تم تسجيل الجهاز بنجاح'; });
      if (token != null && token.isNotEmpty) {
        await _syncNotificationToneTopic();
        _pushTopicReady = true;
        _pushRetryCount = 0;
        _pushRetryTimer?.cancel();
      }
      // Foreground/tap/token listeners registered before APNs token retrieval.
    } catch (e) {
      debugPrint('FCM initialization: $e');
      if (mounted) setState(() => _pushDiagnostic = 'فشل تسجيل الإشعارات: $e');
    } finally {
      _pushSetupRunning = false;
      if (!_pushTopicReady) _schedulePushRetry();
    }
  }
  DateTime? _lastCategoryFetch;
  static const _refreshInterval = Duration(hours: 6);
  bool _fetchingCategories = false;
  int page = 0;
  final names = const ['الرئيسية', 'كفالة الأيتام', 'المدرسة والتعليم', 'التبرعات والمساهمات', 'الأخبار والأنشطة', 'الصور والفيديوهات', 'عن الجمعية', 'حسابي'];
  static const _defaultCategoryOrder = [2, 1, 3, 5, 4, 6];
  static const _categoryLabels = {
    2: 'المدرسة والتعليم', 1: 'كفالة الأيتام',
    3: 'التبرعات والمساهمات', 5: 'الصور والفيديوهات',
    4: 'الأخبار والأنشطة', 6: 'عن الجمعية',
  };
  static const _categoryIcons = {
    2: Icons.school, 1: Icons.groups, 3: Icons.volunteer_activism,
    5: Icons.photo_library, 4: Icons.article, 6: Icons.menu_book,
  };
  List<int> categoryOrder = List.of(_defaultCategoryOrder);
  Set<int> hiddenCategories = {};
  Map<int, String> customCategories = {};
  int? customPage;
  List<Map<String, dynamic>> wpCategories = [];
  List<String> wpCategoryOrder = [];
  Set<String> wpHiddenCategories = {};
  Map<String, int> wpCategoryColors = {};
  Map<String, int> wpCategoryTextColors = {};
  Map<String, int> wpCategoryIconColors = {};
  Map<String, dynamic> remoteTileSettings = {};
  static const _remoteIcons = <String, IconData>{'school': Icons.school, 'groups': Icons.groups, 'favorite': Icons.favorite, 'volunteer_activism': Icons.volunteer_activism, 'article': Icons.article, 'photo_library': Icons.photo_library, 'menu_book': Icons.menu_book, 'home': Icons.home, 'campaign': Icons.campaign, 'public': Icons.public, 'local_library': Icons.local_library, 'auto_stories': Icons.auto_stories};
  Map<String,dynamic> _remoteTile(Map<String,dynamic> category) { final value=remoteTileSettings[_wpKey(category)]; return value is Map ? Map<String,dynamic>.from(value) : {}; }
  Color? _remoteColor(dynamic value) { if(value is! String || value.length!=7 || !value.startsWith('#')) return null; final digits=int.tryParse(value.substring(1),radix:16); return digits==null ? null : Color(0xFF000000 | digits); }
  double _remoteSize(dynamic value,double fallback,double min,double max) => value is num ? value.toDouble().clamp(min,max) : fallback;
  Widget _remoteTileIcon(Map<String,dynamic> category,double fallback) {
    final tile=_remoteTile(category); final size=_remoteSize(tile['icon_size'],fallback,24,100);
    final color=Color(wpCategoryIconColors[_wpKey(category)] ?? 0xFF075C39);
    final url=tile['image_url'];
    final fallbackIcon=Icon(_remoteIcons[tile['icon']] ?? _categoryIcon(category['name'].toString()),size:size,color:color);
    if(url is String && url.startsWith('https://')) return Image.network(url,width:size,height:size,fit:BoxFit.contain,errorBuilder:(_,__,___)=>fallbackIcon);
    return fallbackIcon;
  }
  Future<void> _loadRemoteTiles() async {
    try {
      final response=await http.get(Uri.parse('$_site/wp-json/altaawun/v1/tiles')).timeout(const Duration(seconds:12));
      if(response.statusCode!=200)return;
      final decoded=jsonDecode(utf8.decode(response.bodyBytes));
      if(decoded is! Map)return;
      final settings=Map<String,dynamic>.from(decoded);
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString('altaawun_remote_tiles',jsonEncode(settings));
      if(mounted)setState(()=>remoteTileSettings=settings);
    } catch (_) {}
  }
  Future<void> _restoreRemoteTiles() async {
    final prefs=await SharedPreferences.getInstance();
    try {
      final cached=jsonDecode(prefs.getString('altaawun_remote_tiles') ?? '{}');
      if(cached is Map && mounted)setState(()=>remoteTileSettings=Map<String,dynamic>.from(cached));
    } catch (_) {}
    await _loadRemoteTiles();
  }

  static const _textColors = <Color>[
    Color(0xFF111111), Color(0xFF00552F), Color(0xFF9B1C1C),
    Color(0xFF163C8C), Color(0xFF663399), Color(0xFFFFFFFF),
  ];
  static const _tileColors = <Color>[
    Color(0xFFE3F2E9), Color(0xFFCDE7D8), Color(0xFFF8F7F1),
  ];
  Color _tileColor(Map<String, dynamic> category) {
    final custom = wpCategoryColors[_wpKey(category)];
    if (custom != null) return Color(custom);
    final index = _orderedWpCategories.indexOf(category);
    return _tileColors[(index < 0 ? 0 : index) % _tileColors.length];
  }
  String _wpKey(Map<String, dynamic> c) => '${c['type']}:${c['id']}';
  List<Map<String, dynamic>> get _orderedWpCategories {
    final items = [...wpCategories]..sort((a,b) {
      final ai=wpCategoryOrder.indexOf(_wpKey(a));
      final bi=wpCategoryOrder.indexOf(_wpKey(b));
      if(ai<0 && bi<0) return 0;
      if(ai<0) return 1;
      if(bi<0) return -1;
      return ai.compareTo(bi);
    });
    return items.where((c)=>!wpHiddenCategories.contains(_wpKey(c))).toList();
  }
  bool wpLoading = true;
  String? wpError;
  int? wpSelectedCategory;
  String? wpSelectedTitle;
  String wpSelectedType = 'category';
  Map<String, dynamic>? selectedItem;
  String? checkoutUrl;
  bool _isSlideDestination = false;
  bool _quickDonationOpen = false;
  static const String _site = 'https://aytamaliraq.com';

  Future<void> _loadWordPressCategories({bool silent = false}) async {
    if (_fetchingCategories) return;
    if (silent && _lastCategoryFetch != null &&
        DateTime.now().difference(_lastCategoryFetch!) < _refreshInterval) return;
    _fetchingCategories = true;
    if (!silent && mounted) setState(() { wpLoading = true; wpError = null; });
    try {
      final response = await http.get(
        Uri.parse('$_site/wp-json/altaawun/v1/categories'),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['categories'] is! List) {
        throw const FormatException('Invalid categories response');
      }
      final categories = <Map<String, dynamic>>[];
      for (final item in decoded['categories'] as List) {
        if (item is Map && item['id'] is num && item['name'] is String) {
          categories.add({'id': (item['id'] as num).toInt(), 'name': item['name'] as String, 'type': item['type'] == 'product_cat' ? 'product_cat' : 'category'});
        }
      }
      _lastCategoryFetch = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wp_categories_cache', jsonEncode(categories));
      if (!mounted) return;
      setState(() { wpCategories = categories; wpLoading = false; wpError = null; });
    } catch (_) {
      if (!mounted) return;
      if (!silent || wpCategories.isEmpty) {
        setState(() { wpError = 'تعذر تحميل تصنيفات الجمعية. تحقق من الاتصال بالإنترنت وحاول مرة أخرى.'; wpLoading = false; });
      }
    } finally {
      _fetchingCategories = false;
    }
  }

  void _openWordPressCategory(int id, String title, String type) {
    setState(() { selectedItem = null; checkoutUrl = null; wpSelectedCategory = id; wpSelectedTitle = title; wpSelectedType = type; page = 0; customPage = null; });
  }

  String _plainText(String html) => html
      .replaceAll('&amp;#', '&#')
      .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|[0-9]+);?'), (match) {
        final value = match.group(1)!;
        final code = value.startsWith('x')
            ? int.tryParse(value.substring(1), radix: 16)
            : int.tryParse(value);
        if (code == null || code < 32 || code > 0x10FFFF ||
            (code >= 0xD800 && code <= 0xDFFF)) return match.group(0)!;
        return String.fromCharCode(code);
      })
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&nbsp;', ' ');

  Widget _inAppDetails() {
    final item = selectedItem!;
    final isProduct = wpSelectedType == 'product_cat';
    final title = isProduct ? (item['name'] ?? '').toString()
        : _plainText((item['title']?['rendered'] ?? '').toString());
    final content = isProduct ? (item['full_description'] ?? item['description'] ?? '').toString()
        : (item['content']?['rendered'] ?? '').toString();
    final image = isProduct ? (item['image'] ?? '').toString() : _postImage(item);
    final price = (item['price'] ?? '').toString();
    final link = (item['link'] ?? '').toString();
    final uri = Uri.tryParse(link);
    final valid = uri != null && uri.scheme == 'https' &&
        (uri.host == 'aytamaliraq.com' || uri.host == 'www.aytamaliraq.com');
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextButton.icon(onPressed: () => setState(() => selectedItem = null),
        icon: const Icon(Icons.arrow_forward), label: Text(page == 4 && wpSelectedCategory == null ? 'العودة إلى الأخبار' : 'العودة إلى التصنيف')),
      if (image.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(14),
        child: Image.network(image, height: 240, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported, size: 60))),
      const SizedBox(height: 12),
      if (!isProduct) const Padding(padding: EdgeInsets.only(bottom: 10),
        child: Text('تفاصيل الخبر', style: TextStyle(fontSize: 16, color: green, fontWeight: FontWeight.bold))),
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.35)),
      if (price.isNotEmpty && defaultTargetPlatform != TargetPlatform.iOS) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(_plainText(price), style: const TextStyle(fontSize: 19, color: green))),
      if (content.isNotEmpty && isProduct) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_plainText(content), style: const TextStyle(fontSize: 16, height: 1.7))),
      if (content.isNotEmpty && !isProduct) SizedBox(height: MediaQuery.sizeOf(context).height * 0.72, child: _HtmlContent(content: content, onLink: (url) {
        final uri = Uri.tryParse(url);
        if (uri == null || uri.scheme != 'https') return;
        if (uri.host != 'aytamaliraq.com' && uri.host != 'www.aytamaliraq.com') return;
        final path = uri.path.toLowerCase();
        final isDonation = path.contains('/checkout') || path.contains('/cart') ||
            path.contains('/order-pay') || uri.queryParameters.containsKey('add-to-cart');
        if (isDonation && defaultTargetPlatform != TargetPlatform.iOS) setState(() => checkoutUrl = url);
      })),
      if (isProduct && defaultTargetPlatform != TargetPlatform.iOS) FilledButton.icon(
        onPressed: valid ? () async {
          final productId = int.tryParse((item['id'] ?? '').toString());
          final productType = (item['type'] ?? 'simple').toString();
          // Simple sponsorships go directly to the cart, not to a full
          // WordPress product page containing unrelated links and products.
          final isSponsorship = RegExp(r'يتيم|يتيمة|أيتام|ايتام|كفال|orphan|sponsor', caseSensitive: false).hasMatch('$title ${wpSelectedTitle ?? ""}');
          int months = 1;
          if (isSponsorship && productId != null && productId > 0 && productType == 'simple') {
            final choice = await showDialog<int>(context: context, builder: (ctx) => SimpleDialog(
              title: const Text('اختر مدة الكفالة'),
              children: [for (final m in [1, 3, 6, 12]) SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, m),
                child: Text(m == 1 ? 'شهر واحد' : m == 12 ? 'سنة كاملة' : '$m أشهر'))],
            ));
            if (choice == null || !mounted) return;
            months = choice;
          }
          final target = productId != null && productId > 0 && productType == 'simple'
              ? 'https://www.aytamaliraq.com/cart/?add-to-cart=$productId&quantity=$months'
              : link;
          setState(() => checkoutUrl = target);
        } : null,
        icon: const Icon(Icons.volunteer_activism_outlined), label: const Text('اختيار الكفالة وإضافتها للسلة')),
    ]);
  }

  Widget _inAppCheckout() => Column(children: [
    TextButton.icon(onPressed: () => setState(() => checkoutUrl = null),
      icon: const Icon(Icons.arrow_forward), label: const Text('العودة إلى التطبيق')),
    Expanded(child: _CheckoutContent(key: ValueKey('$checkoutUrl/$_isSlideDestination'), url: checkoutUrl ?? 'https://www.aytamaliraq.com/cart/', allowSiteNavigation: _isSlideDestination, onPageNotFound: () {
      if (!mounted || !_isSlideDestination) return;
      setState(() { checkoutUrl = null; _isSlideDestination = false; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر العثور على الصفحة أو الخبر')));
    }, onCartCount: (count) {
      if (mounted && _cartCount != count) setState(() => _cartCount = count);
    })),
  ]);

  String _postImage(dynamic post) {
    if (post is! Map) return '';
    final direct = (post['featured_image_url'] ?? '').toString();
    if (direct.isNotEmpty) return direct;
    final embedded = post['_embedded'];
    if (embedded is Map) {
      final media = embedded['wp:featuredmedia'];
      if (media is List && media.isNotEmpty && media.first is Map) {
        final image = (media.first['source_url'] ?? '').toString();
        if (image.isNotEmpty) return image;
      }
    }
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    final match = RegExp(r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)''',
      caseSensitive: false).firstMatch(content);
    final src = (match?.group(1) ?? '').replaceAll('&amp;', '&');
    if (src.isEmpty) {
      final youtube = RegExp(
        r'''(?:youtube\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})''',
        caseSensitive: false).firstMatch(content.replaceAll('&amp;', '&'));
      if (youtube != null) return 'https://img.youtube.com/vi/${youtube.group(1)}/hqdefault.jpg';
    }
    if (src.startsWith('//')) return 'https:$src';
    if (src.startsWith('/')) return '$_site$src';
    return src.startsWith('https://') || src.startsWith('http://') ? src : '';
  }

  bool _postHasVideo(dynamic post) {
    if (post is! Map) return false;
    final content = (post['content'] is Map
        ? (post['content']['rendered'] ?? '') : '').toString();
    return RegExp(r'<video\b|<iframe\b|youtube\.com|youtu\.be|vimeo\.com|\.mp4',
      caseSensitive: false).hasMatch(content);
  }

  String _selectedCategoryImage() {
    for (final category in wpCategories) {
      if (category['id'] == wpSelectedCategory &&
          category['type'] == wpSelectedType) {
        return (category['image'] ?? '').toString();
      }
    }
    return '';
  }

  Widget _wordPressPosts() {
    final id = wpSelectedCategory!;
    final isProducts = wpSelectedType == 'product_cat';
    return FutureBuilder<http.Response>(
      key: ValueKey(id),
      future: http.get(Uri.parse(isProducts
        ? '$_site/wp-json/altaawun/v1/products?category=$id'
        : '$_site/wp-json/wp/v2/posts?categories=$id&per_page=30&_embed=1')).timeout(const Duration(seconds: 15)),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || snapshot.data?.statusCode != 200) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('تعذر تحميل مقالات هذا التصنيف'),
            TextButton(onPressed: () => setState(() {}), child: const Text('إعادة المحاولة')),
            TextButton(onPressed: () => go(0), child: const Text('العودة للرئيسية')),
          ]));
        }
        try {
          final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
          final posts = isProducts ? (decoded['products'] as List) : (decoded as List);
          return ListView(children: [
            ListTile(
              leading: _selectedCategoryImage().isNotEmpty
                  ? ClipRRect(borderRadius: BorderRadius.circular(8),
                      child: Image.network(_selectedCategoryImage(), width: 62,
                        height: 62, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(Icons.folder)))
                  : const Icon(Icons.folder_outlined, color: green),
              title: Text(wpSelectedTitle ?? 'التصنيف',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 21)),
              trailing: IconButton(icon: const Icon(Icons.home), onPressed: () => go(0))),
            if (posts.isEmpty) const Padding(
              padding: EdgeInsets.all(28), child: Center(child: Text('لا توجد مقالات في هذا التصنيف حاليًا'))),
            for (final post in posts) ...[
              InkWell(
                onTap: () => setState(() => selectedItem = Map<String, dynamic>.from(post as Map)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 94, height: 82,
                        child: Stack(children: [
                          Positioned.fill(child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: (isProducts ? (post['image'] ?? '').toString() : _postImage(post)).isNotEmpty
                              ? Image.network(isProducts ? (post['image'] ?? '').toString() : _postImage(post),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined, color: green))
                              : const Icon(Icons.image_outlined, color: green),
                          )),
                          if (!isProducts && _postHasVideo(post))
                            const Positioned(bottom: 4, right: 4,
                              child: Icon(Icons.play_circle_fill, color: Colors.white, size: 26)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isProducts ? (post['name'] ?? '').toString()
                              : _plainText((post['title']?['rendered'] ?? '').toString()),
                            maxLines: 3, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.3)),
                          const SizedBox(height: 7),
                          Text(isProducts ? (post['price'] ?? '').toString()
                              : (wpSelectedTitle ?? 'أخبار'),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          if (!isProducts && (post['date'] ?? '').toString().isNotEmpty)
                            Text((post['date'] ?? '').toString().split('T').first,
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, indent: 14, endIndent: 14),
            ],
          ]);
        } catch (_) {
          return const Center(child: Text('تعذر قراءة بيانات المقالات'));
        }
      },
    );
  }
  String _labelFor(int id) => customCategories[id] ?? _categoryLabels[id] ?? 'تصنيف';

  @override
  void initState() {
    super.initState();
    unawaited(_refreshInbox());
    _loadAppSlides();
    _loadCategorySettings();
    _restoreRemoteTiles();
    // Restore the saved topic preference before subscribing to Firebase topics.
    unawaited(_restorePushPreferencesAndRegister());
    _pendingIosTap.addListener(_consumeIosTap);
    _consumeIosTap();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_consumeNativeIosTap()));
      _nativeTapTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          unawaited(_consumeNativeIosTap());
        }
      });
    }
    notificationTapUrl.addListener(_onLocalNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLocalNotificationTap());
    WidgetsBinding.instance.addObserver(this);
    _loadCachedWordPressCategories();
  }

  Future<void> _loadCachedWordPressCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('wp_categories_cache');
    if (cached != null) {
      try {
        final items = jsonDecode(cached) as List;
        if (mounted) {
          setState(() {
            wpCategories = items.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            wpLoading = false;
          });
        }
      } catch (_) {}
    }
    await _loadWordPressCategories(silent: cached != null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshInbox());
      _loadWordPressCategories(silent: true);
      _loadRemoteTiles();
      // APNs may register after the first startup attempt; retry on resume.
      if (!_pushSetupRunning && (_fcmToken == null || defaultTargetPlatform == TargetPlatform.iOS)) {
        _pushRetryCount = 0;
        unawaited(_setupPush());
      }
    }
  }

  @override
  void dispose() {
    _slideTimer?.cancel();
    _pushRetryTimer?.cancel();
    _nativeTapTimer?.cancel();
    _pendingIosTap.removeListener(_consumeIosTap);
    notificationTapUrl.removeListener(_onLocalNotificationTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    // Reset legacy saved tile overrides once (including former yellow).
    // Subsequent manual customization remains persistent.
    if (!(prefs.getBool('home_palette_nov2026_migrated') ?? false)) {
      await prefs.remove('home_wp_category_colors');
      await prefs.remove('home_wp_category_text_colors');
      await prefs.remove('home_wp_category_icon_colors');
      await prefs.setBool('home_palette_nov2026_migrated', true);
    }
    final savedOrder = prefs.getStringList('home_category_order');
    final savedTileSize = prefs.getString('home_tile_size') ?? 'medium';
    final parsed = savedOrder?.map(int.tryParse).whereType<int>().toList();
    final savedHidden = prefs.getStringList('home_category_hidden') ?? [];
    final savedCustom = prefs.getStringList('home_custom_categories') ?? [];
    final custom = <int, String>{};
    for (final item in savedCustom) {
      final separator = item.indexOf('|');
      if (separator < 0) continue;
      final id = int.tryParse(item.substring(0, separator));
      final name = item.substring(separator + 1).trim();
      if (id != null && id >= 100 && name.isNotEmpty) custom[id] = name;
    }
    if (!mounted) return;
    setState(() {
      _homeTileSize = ['small', 'medium', 'large'].contains(savedTileSize) ? savedTileSize : 'medium';
      wpCategoryOrder = prefs.getStringList('home_wp_category_order') ?? [];
      wpHiddenCategories = (prefs.getStringList('home_wp_category_hidden') ?? []).toSet();
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_colors') ?? '{}') as Map;
        wpCategoryColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_text_colors') ?? '{}') as Map;
        wpCategoryTextColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryTextColors = {}; }
      try {
        final raw = jsonDecode(prefs.getString('home_wp_category_icon_colors') ?? '{}') as Map;
        wpCategoryIconColors = raw.map((k,v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) { wpCategoryIconColors = {}; }
      customCategories = custom;
      final valid = {..._defaultCategoryOrder, ...custom.keys};
      if (parsed != null && parsed.toSet().length == parsed.length &&
          parsed.toSet().containsAll(valid) && valid.containsAll(parsed)) {
        categoryOrder = parsed;
      } else {
        categoryOrder = [..._defaultCategoryOrder, ...custom.keys];
      }
      hiddenCategories = savedHidden.map(int.tryParse).whereType<int>()
          .where(valid.contains).toSet();
    });
  }

  Future<void> _saveCategorySettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('home_tile_size', _homeTileSize);
    await prefs.setStringList('home_wp_category_order', wpCategoryOrder);
    await prefs.setStringList('home_wp_category_hidden', wpHiddenCategories.toList());
    await prefs.setString('home_wp_category_colors', jsonEncode(wpCategoryColors));
    await prefs.setString('home_wp_category_text_colors', jsonEncode(wpCategoryTextColors));
    await prefs.setString('home_wp_category_icon_colors', jsonEncode(wpCategoryIconColors));
    await prefs.setStringList('home_category_order',
        categoryOrder.map((id) => '$id').toList());
    await prefs.setStringList('home_category_hidden',
        hiddenCategories.map((id) => '$id').toList());
    await prefs.setStringList('home_custom_categories',
        customCategories.entries.map((e) => '${e.key}|${e.value}').toList());
  }

  void _addCategoryInline(String value, StateSetter refreshSheet) {
    final name = value.trim();
    if (name.isEmpty) return;
    final id = customCategories.keys.fold<int>(99, (max, x) => x > max ? x : max) + 1;
    refreshSheet(() {
      customCategories[id] = name;
      categoryOrder.add(id);
    });
    if (mounted) setState(() {});
    _saveCategorySettings();
  }

  void _openCustomCategory(int id) {
    setState(() { customPage = id; page = 0; });
  }

  Future<Color?> _pickCustomColor(Color initial, String title) async {
    HSVColor selected = HSVColor.fromColor(initial);
    return showDialog<Color>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 64,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: selected.toColor(),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
              ),
              const SizedBox(height: 12),
              const Text('درجة اللون'),
              Slider(
                value: selected.hue,
                min: 0, max: 360,
                onChanged: (value) => refresh(() => selected = selected.withHue(value)),
              ),
              const Text('قوة اللون'),
              Slider(
                value: selected.saturation,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withSaturation(value)),
              ),
              const Text('الإضاءة'),
              Slider(
                value: selected.value,
                min: 0, max: 1,
                onChanged: (value) => refresh(() => selected = selected.withValue(value)),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected.toColor()),
              child: const Text('حفظ اللون'),
            ),
          ],
        ),
      ),
    );
  }

  void _manageCategories() {
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final items = [...wpCategories]..sort((a,b) {
            final ai=wpCategoryOrder.indexOf(_wpKey(a));
            final bi=wpCategoryOrder.indexOf(_wpKey(b));
            if(ai<0 && bi<0) return 0;
            if(ai<0) return 1;
            if(bi<0) return -1;
            return ai.compareTo(bi);
          });
          return SafeArea(child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .76,
            child: Column(children: [
              const Padding(padding: EdgeInsets.all(12), child: Text(
                'تخصيص الواجهة الرئيسية',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('اختر من تصنيفات WordPress الموجودة فقط، واسحب لتغيير ترتيب ظهورها في الصفحة الرئيسية.')),
              Padding(padding: const EdgeInsets.all(12), child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value:'small',label:Text('صغير')),
                  ButtonSegment(value:'medium',label:Text('متوسط')),
                  ButtonSegment(value:'large',label:Text('كبير')),
                ],
                selected: {_homeTileSize},
                onSelectionChanged: (values) {
                  refreshSheet(() => _homeTileSize = values.first);
                  setState(() {});
                  _saveCategorySettings();
                },
              )),
              Expanded(child: items.isEmpty
                ? const Center(child: Text('لا توجد تصنيفات محمّلة من WordPress. افتح تصنيفات التطبيق لتحديثها.'))
                : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorder: (oldIndex,newIndex) {
                    if(newIndex>oldIndex) newIndex--;
                    final moved=items.removeAt(oldIndex);
                    items.insert(newIndex,moved);
                    refreshSheet(() => wpCategoryOrder=items.map(_wpKey).toList());
                    setState(() {});
                    _saveCategorySettings();
                  },
                  itemBuilder: (context,index) {
                    final item=items[index];
                    final key=_wpKey(item);
                    return ListTile(
                      key: ValueKey(key),
                      leading: ReorderableDragStartListener(
                        index:index, child:const Icon(Icons.drag_handle,color:green)),
                      title: Text(item['name'] as String),
                      subtitle: Text(item['type']=='product_cat'?'تصنيف منتجات':'تصنيف مقالات'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'اختيار لون المربع',
                          icon: Icon(Icons.palette, color: Color(wpCategoryColors[key] ?? 0xFF006633)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryColors[key] ?? 0xFFE3F2E9),
                              'لون خلفية المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الكتابة',
                          icon: Icon(Icons.format_color_text, color: Color(wpCategoryTextColors[key] ?? 0xFF075C39)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryTextColors[key] ?? 0xFF075C39),
                              'لون كتابة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryTextColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        IconButton(
                          tooltip: 'اختيار لون الأيقونة',
                          icon: Icon(Icons.auto_awesome, color: Color(wpCategoryIconColors[key] ?? 0xFF00642D)),
                          onPressed: () async {
                            final chosen = await _pickCustomColor(
                              Color(wpCategoryIconColors[key] ?? 0xFF00642D),
                              'لون أيقونة المربع',
                            );
                            if (chosen == null || !mounted) return;
                            refreshSheet(() => wpCategoryIconColors[key] = chosen.toARGB32());
                            setState(() {});
                            await _saveCategorySettings();
                          },
                        ),
                        Switch(
                        value: !wpHiddenCategories.contains(key),
                        onChanged: (visible) {
                          refreshSheet(() {
                            if(visible) {wpHiddenCategories.remove(key);}
                            else {wpHiddenCategories.add(key);}
                          });
                          setState(() {});
                          _saveCategorySettings();
                        },
                      ),
                      ]),
                    );
                  },
                )),
              Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                TextButton(onPressed: () {
                  refreshSheet(() {
                    wpCategoryOrder=[];
                    wpHiddenCategories.clear();
                    _homeTileSize='medium';
                    wpCategoryColors.clear();
                    wpCategoryTextColors.clear();
                    wpCategoryIconColors.clear();
                  });
                  setState(() {});
                  _saveCategorySettings();
                }, child: const Text('استعادة الافتراضي')),
                const Spacer(),
                FilledButton(onPressed: () async {
                  await _saveCategorySettings();
                  if(sheetContext.mounted) Navigator.pop(sheetContext);
                }, child: const Text('حفظ')),
              ])),
            ]),
          ));
        },
      ),
    );
  }

  void _openVoiceAssistant() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CharityVoiceAssistant(
        onNavigate: (destination) {
          go(destination);
          Navigator.of(context).pop();
        },
        onOpenPost: (post) {
          _openNewsPost(post);
          Navigator.of(context).pop();
        },
      ),
    ));
  }

  void _openCart() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() { checkoutUrl = 'https://www.aytamaliraq.com/cart/'; _cartRefreshKey++; });
  }

  void _openQuickDonation() {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    setState(() {
      page = 3;
      customPage = null;
      wpSelectedCategory = null;
      selectedItem = null;
      checkoutUrl = null;
      _isSlideDestination = false;
      _quickDonationOpen = true;
    });
  }

  void _openQuickDonationCheckout(String url) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' ||
        !['aytamaliraq.com', 'www.aytamaliraq.com'].contains(uri.host.toLowerCase()) ||
        !uri.queryParameters.containsKey('altaawun_qd') ||
        !uri.queryParameters.containsKey('qd_sig')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذر فتح رابط الدفع المعتمد من موقع الجمعية.'),
      ));
      return;
    }
    setState(() {
      checkoutUrl = url;
      _isSlideDestination = false;
      _cartRefreshKey++;
    });
  }

  Widget _quickDonationPage() => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      TextButton.icon(
        onPressed: () => go(3),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى التبرعات والمساهمات'),
      ),
      const SizedBox(height: 8),
      AltaawunQuickDonation(onCheckoutUrl: _openQuickDonationCheckout),
    ],
  );

  void go(int value) => setState(() {
    page = value;
    customPage = null;
    wpSelectedCategory = null;
    selectedItem = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    _quickDonationOpen = false;
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    // Only the homepage header uses the approved horizontal arrangement.
    // All other pages retain their original AppBar and the homepage body is unchanged.
    appBar: page == 0 && customPage == null &&
        wpSelectedCategory == null && selectedItem == null &&
        checkoutUrl == null
      ? PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 96,
              decoration: const BoxDecoration(
                color: Colors.white,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LayoutBuilder(builder: (headerContext, constraints) {
                final compact = constraints.maxWidth < 380;
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(children: [
                    _Emblem(size: compact ? 66 : 76),
                    Container(
                      width: 2,
                      height: compact ? 56 : 65,
                      color: const Color(0xFF075C39),
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    Expanded(child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('جمعية التعاون الخيرية',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 14 : 17,
                              fontWeight: FontWeight.w900,
                              height: 1.3,
                            )),
                          const SizedBox(height: 3),
                          Text('نصنع لهم مستقبلًا أفضل',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF075C39),
                              fontSize: compact ? 10 : 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            )),
                        ],
                      ),
                    )),
                    IconButton(
                      tooltip: 'الإشعارات',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: _inboxIcon(),
                      onPressed: _showInbox,
                    ),
                    // The custom homepage AppBar must also expose the cart.
                    // Previously only the secondary AppBar had this action.
                    if (defaultTargetPlatform != TargetPlatform.iOS)
                      IconButton(
                        tooltip: 'سلة الكفالات والتبرعات',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40, minHeight: 42),
                        onPressed: _openCart,
                        icon: Badge(
                          isLabelVisible: _cartCount != null && _cartCount! > 0,
                          label: Text((_cartCount ?? 0).toString()),
                          child: const Icon(Icons.volunteer_activism_outlined,
                            color: Color(0xFF075C39)),
                        ),
                      ),
                    Builder(builder: (menuContext) => IconButton(
                      tooltip: 'القائمة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36, minHeight: 42),
                      icon: const Icon(Icons.menu,
                        color: Color(0xFF075C39)),
                      onPressed: () => Scaffold.of(menuContext).openDrawer(),
                    )),
                  ]),
                );
              }),
            ),
          ),
        )
      : AppBar(
      toolbarHeight: page == 0 ? 154 : 86,
      backgroundColor: Colors.white,
      foregroundColor: deepGreen,
      leading: Builder(builder: (context) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer())),
      titleSpacing: 0,
      title: page == 0 ? const Column(mainAxisSize: MainAxisSize.min, children: [
        // Keep emblem at its intended size; shrink text only if necessary.
        _Emblem(size: 86),
        SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, child: Text('جمعية التعاون الخيرية',
          maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
        FittedBox(fit: BoxFit.scaleDown, child: Text('مدرسة الأيتام وكفالتهم',
          maxLines: 1, style: TextStyle(fontSize: 12))),
      ]) : Text(names[page], style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      actions: [if (defaultTargetPlatform != TargetPlatform.iOS) IconButton(
        tooltip: 'سلة الكفالات والتبرعات',
        onPressed: _openCart,
        icon: Badge(
          isLabelVisible: _cartCount != null && _cartCount! > 0,
          label: Text((_cartCount ?? 0).toString()),
          child: const Icon(Icons.volunteer_activism_outlined, color: green),
        ),
      ), if (page == 0) IconButton(
        tooltip: 'الإشعارات',
        onPressed: _showInbox,
        icon: _inboxIcon(),
      )],
    ),
    drawer: Drawer(child: SafeArea(child: Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(24), color: green,
        child: const Column(children: [_Emblem(size: 76), SizedBox(height: 12),
          Text('جمعية التعاون الخيرية', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold))])),
      ListTile(
        leading: const Icon(Icons.refresh, color: green),
        title: const Text('تصنيفات التطبيق'),
        subtitle: const Text('تُحدّث تلقائيًا من لوحة إدارة الموقع'),
        onTap: () { Navigator.pop(context); go(0); },
      ),
      if (defaultTargetPlatform != TargetPlatform.iOS) ListTile(leading: const Icon(Icons.volunteer_activism_outlined, color: green),
        title: const Text('سلة الكفالات والتبرعات'),
        onTap: () { Navigator.pop(context); _openCart(); }),
      ListTile(
        leading: const Icon(Icons.settings_outlined, color: green),
        title: const Text('الإعدادات'),
        subtitle: const Text('جميع خيارات التطبيق من صفحة حسابي'),
        onTap: () { Navigator.pop(context); go(7); _openAppSettings(); },
      ),
      Expanded(child: ListView(children: [
        for (var i = 0; i < names.length; i++)
          ListTile(
            leading: Icon(_icons[i], color: green), title: Text(names[i]),
            onTap: () { Navigator.pop(context); go(i); },
          ),
      ])),
    ]))),
    body: Stack(children: [
      IndexedStack(index: checkoutUrl == null ||
          (defaultTargetPlatform == TargetPlatform.iOS && !_isSlideDestination) ? 0 : 1, children: [
      selectedItem != null ? _inAppDetails() : wpSelectedCategory != null ? _wordPressPosts() : _quickDonationOpen ? _quickDonationPage() : customPage != null ? _customSection(customPage!) : page == 0 ? _home() : page == 7 ? _accountPage() : _section(),
      if (defaultTargetPlatform != TargetPlatform.iOS || _isSlideDestination)
          _inAppCheckout() else const SizedBox.shrink(),
      ]),
      // Separate same-origin cart reader: initialise the badge when the app starts,
      // even if the customer has not opened the visible WooCommerce checkout.
      if (defaultTargetPlatform != TargetPlatform.iOS) Offstage(
        offstage: true,
        child: SizedBox(width: 1, height: 1,
          child: _CheckoutContent(
            key: ValueKey('cart-reader-$_cartRefreshKey'),
            url: 'https://www.aytamaliraq.com/cart/',
            onCartCount: (count) {
              if (mounted && _cartCount != count) setState(() => _cartCount = count);
            },
          ),
        ),
      ),
    ]),
    bottomNavigationBar: NavigationBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      height: 72,
      selectedIndex: [0, 3, 4, 1, 7].indexOf(page) < 0 ? 0 : [0, 3, 4, 1, 7].indexOf(page),
      onDestinationSelected: (index) => go([0, 3, 4, 1, 7][index]),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
        NavigationDestination(icon: Icon(Icons.favorite_border), label: 'تبرع'),
        NavigationDestination(icon: Icon(Icons.article_outlined), label: 'الأخبار'),
        NavigationDestination(icon: Icon(Icons.volunteer_activism_outlined), label: 'كفالة'),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'حسابي'),
      ],
    ),
  );

  static const _icons = [
    Icons.home, Icons.favorite, Icons.school, Icons.volunteer_activism,
    Icons.article, Icons.photo_library, Icons.menu_book, Icons.person_outline,
  ];

  Widget _customSection(int id) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      TextButton.icon(
        onPressed: () => go(0),
        icon: const Icon(Icons.arrow_forward),
        label: const Text('العودة إلى الرئيسية'),
      ),
      const SizedBox(height: 30),
      const Icon(Icons.folder_open, size: 86, color: green),
      const SizedBox(height: 18),
      Text(_labelFor(id), textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      const Text('هذا التصنيف جاهز للعرض. يمكن ربط محتواه لاحقًا بموقع الجمعية.',
          textAlign: TextAlign.center),
    ],
  );

  IconData _categoryIcon(String name) {
    if (RegExp(r'كفال|يتيم|أيتام|ايتام').hasMatch(name)) return Icons.volunteer_activism_outlined;
    if (RegExp(r'مناشد|إنسان').hasMatch(name)) return Icons.favorite_border;
    if (RegExp(r'غذائ|سلة').hasMatch(name)) return Icons.shopping_basket_outlined;
    if (RegExp(r'مدرس|طالب|تعليم').hasMatch(name)) return Icons.school_outlined;
    if (RegExp(r'تبرع|صدقات').hasMatch(name)) return Icons.favorite_outline;
    return Icons.folder_open;
  }

  Widget _home() => ListView(padding: EdgeInsets.zero, children: [
    const SizedBox(height: 12),
    if (_appSlides.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _remoteSlider()) else Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 240, child: Stack(fit: StackFit.expand, children: [
      Image.asset(
        'assets/home_hero.jpg',
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF194B2F), Color(0xFF00642D)]))),
      ),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.centerLeft, end: Alignment.centerRight,
        colors: [Colors.transparent, Color(0xE8004C29)]))),
      Positioned(top: 28, right: 18, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: const [
          Text('بكفالتك\nنمنحهم\nمستقبلًا أفضل',
            style: TextStyle(fontSize: 29, color: Colors.white, fontWeight: FontWeight.w900, height: 1.3)),
        ],
      )),
      Positioned(bottom: 18, right: 18, child: FilledButton.icon(
        onPressed: () => go(1),
        style: FilledButton.styleFrom(backgroundColor: green, side: const BorderSide(color: Colors.white)),
        icon: const Icon(Icons.favorite_border), label: const Text('كفالة يتيم',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
      )),
    ])))),
    if (defaultTargetPlatform != TargetPlatform.iOS)
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined, size: 25),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Text('تبرع الآن', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ),
    Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      GridView.count(
        shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: _homeTileSize == 'small' ? 3 : (_homeTileSize == 'large' ? 1 : 2),
        mainAxisSpacing: 9, crossAxisSpacing: 9,
        mainAxisExtent: _orderedWpCategories.fold<double>(_homeTileSize == 'small' ? 112 : (_homeTileSize == 'large' ? 190 : 160), (height, category) { final value=_remoteSize(_remoteTile(category)['tile_height'],height,90,260); return value>height?value:height; }),
        children: [
          for (final category in _orderedWpCategories)
            Material(
              color: _tileColor(category),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openWordPressCategory(
                    category['id'] as int, category['name'] as String,
                    category['type'] as String),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _remoteTileIcon(category, _homeTileSize == 'small' ? 26 : (_homeTileSize == 'large' ? 46 : 36)),
                  const SizedBox(height: 7),
                  Flexible(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(category['name'] as String,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: _homeTileSize == 'small' ? 11 : (_homeTileSize == 'large' ? 18 : 14), fontWeight: FontWeight.bold, color: Color(wpCategoryTextColors[_wpKey(category)] ?? 0xFF075C39)))),
                  ),
                ]),
              ),
            ),
        ],
      ),
      if (wpLoading)
        const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())
      else if (wpError != null)
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Text(wpError!, textAlign: TextAlign.center),
          TextButton(onPressed: _loadWordPressCategories, child: const Text('إعادة المحاولة')),
        ]))
      else if (wpCategories.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
          child: Text('لم يتم اختيار تصنيفات للتطبيق من لوحة ووردبريس بعد.',
            textAlign: TextAlign.center)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('أحدث الأخبار', style: TextStyle(color: deepGreen, fontSize: 22, fontWeight: FontWeight.w900)),
        TextButton(onPressed: () => go(4), child: const Text('عرض الكل')),
      ]),
      _newsFeed(homePreview: true),
      Center(child: TextButton.icon(onPressed: () => go(4),
        icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأخبار'))),
    ])),
  ]);

  Widget _shortcut(IconData icon, String title, int destination, {Color color = green}) =>
    Material(color: Colors.white, borderRadius: BorderRadius.circular(14),
      child: InkWell(borderRadius: BorderRadius.circular(14), onTap: () => destination >= 100 ? _openCustomCategory(destination) : go(destination),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(height: 9),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ])));

  Widget _sponsorshipProducts() {
    final categories = wpCategories.where((c) =>
      c['type'] == 'product_cat' &&
      RegExp(r'كفال|يتيم|أيتام|ايتام|orphan|sponsor', caseSensitive: false)
        .hasMatch((c['name'] ?? '').toString())).toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(20),
        child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16),
        child: Text('لا يوجد تصنيف كفالات منشور حاليًا', textAlign: TextAlign.center));
    }
    final category = categories.first;
    final id = category['id'] as int;
    final title = (category['name'] ?? 'اكفل يتيمًا').toString();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('الأيتام المتاحون للكفالة',
        style: TextStyle(fontSize: 21, color: deepGreen, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      FutureBuilder<http.Response>(
        future: http.get(Uri.parse('$_site/wp-json/altaawun/v1/products?category=$id'))
          .timeout(const Duration(seconds: 15)),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: Padding(padding: EdgeInsets.all(20),
              child: CircularProgressIndicator()));
          }
          if (snapshot.hasError || snapshot.data?.statusCode != 200) {
            return const Text('تعذر تحميل الأيتام، تحقق من اتصال الإنترنت');
          }
          try {
            final decoded = jsonDecode(utf8.decode(snapshot.data!.bodyBytes));
            final products = (decoded['products'] as List).whereType<Map>().take(10).toList();
            if (products.isEmpty) return const Text('لا توجد كفالات منشورة حاليًا');
            return Column(children: [
              for (final product in products) Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(padding: const EdgeInsets.all(12), child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text((product['name'] ?? '').toString(), textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (defaultTargetPlatform != TargetPlatform.iOS)
                         Text(_plainText((product['price'] ?? '').toString()),
                           style: const TextStyle(fontSize: 15, color: green)),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () => setState(() {
                          wpSelectedType = 'product_cat';
                          wpSelectedCategory = id;
                          wpSelectedTitle = title;
                          selectedItem = Map<String, dynamic>.from(product);
                          checkoutUrl = null;
                        }),
                        child: Text(defaultTargetPlatform == TargetPlatform.iOS ? 'عرض التفاصيل' : 'اكفل الآن')),
                    ])),
                    const SizedBox(width: 12),
                    ClipRRect(borderRadius: BorderRadius.circular(9),
                      child: (product['image'] ?? '').toString().isNotEmpty
                        ? Image.network((product['image'] ?? '').toString(), width: 100, height: 112,
                            fit: BoxFit.cover, errorBuilder: (_, __, ___) =>
                              const SizedBox(width: 100, child: Icon(Icons.person_outline)))
                        : const SizedBox(width: 100, height: 112,
                            child: Icon(Icons.person_outline, color: green, size: 44))),
                  ]),
                )),
              TextButton.icon(
                onPressed: () => _openWordPressCategory(id, title, 'product_cat'),
                icon: const Icon(Icons.arrow_back), label: const Text('المزيد — جميع الأيتام')),
            ]);
          } catch (_) {
            return const Text('تعذر قراءة بيانات الكفالات');
          }
        },
      ),
    ]);
  }

  Widget _donationCategories() {
    final categories = wpCategories.where((c) => c['type'] == 'product_cat').toList();
    if (wpLoading && wpCategories.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
    }
    if (categories.isEmpty) {
      return Column(children: [
        const Text('لا توجد حالات تبرع أو كفالة منشورة حاليًا.'),
        TextButton.icon(onPressed: () => _loadWordPressCategories(),
          icon: const Icon(Icons.refresh), label: const Text('تحديث الحالات')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('حالات التبرع والكفالة', style: TextStyle(
        fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      const SizedBox(height: 12),
      for (final category in categories) Card(
        child: ListTile(
          leading: const Icon(Icons.volunteer_activism, color: green),
          title: Text((category['name'] ?? '').toString()),
          subtitle: const Text('عرض الحالات والتفاصيل'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _openWordPressCategory(
            category['id'] as int, (category['name'] ?? '').toString(), 'product_cat'),
        ),
      ),
      const Padding(padding: EdgeInsets.all(8),
        child: Text('يتم إتمام أي تبرع متاح عبر موقع الجمعية داخل التطبيق، ولا يجمع التطبيق بيانات الدفع مباشرة.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
    ]);
  }

  Future<List<Map<String, dynamic>>>? _newsCache;
  Future<List<Map<String, dynamic>>> _fetchNews() async {
    final uri = Uri.parse('https://www.aytamaliraq.com/wp-json/wp/v2/posts?_embed=1&per_page=50&orderby=date&order=desc');
    final response = await http.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw Exception('تعذر تحميل الأخبار');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) throw Exception('استجابة غير متوقعة');
    return data.whereType<Map<String, dynamic>>().toList();
  }

  void _refreshNews() => setState(() { _newsCache = _fetchNews(); });

  void _openNewsPost(Map<String, dynamic> post) => setState(() {
    page = 4;
    wpSelectedType = 'category';
    wpSelectedCategory = null;
    checkoutUrl = null;
    _isSlideDestination = false;
    selectedItem = Map<String, dynamic>.from(post);
  });

  Widget _newsFeed({bool homePreview = false}) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _newsCache ??= _fetchNews(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Column(children: [
          const Text('تعذر تحميل الأخبار. تحقق من الإنترنت وحاول مجددًا.'),
          TextButton.icon(onPressed: _refreshNews, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
        ]);
      }
      final allPosts = snapshot.data ?? [];
      final posts = homePreview ? allPosts.take(10).toList() : allPosts.take(50).toList();
      if (posts.isEmpty) return const Center(child: Text('لا توجد أخبار منشورة حاليًا'));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!homePreview) Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('آخر ' + posts.length.toString() + ' خبر', textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: deepGreen))),
        for (final post in posts) Column(children: [
          InkWell(
            onTap: () => _openNewsPost(post),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_plainText((post['title']?['rendered'] ?? '').toString()),
                    textAlign: TextAlign.right, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.35)),
                  const SizedBox(height: 7),
                  Text((post['date'] ?? '').toString().split('T').first,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ])),
                const SizedBox(width: 12),
                ClipRRect(borderRadius: BorderRadius.circular(10), child:
                  _postImage(post).isNotEmpty
                    ? Image.network(_postImage(post), width: 92, height: 86, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(width: 92, height: 86,
                          child: Icon(Icons.article_outlined, color: green)))
                    : const SizedBox(width: 92, height: 86,
                        child: Icon(Icons.article_outlined, color: green, size: 35))),
              ]),
            ),
          ),
          const Divider(height: 1),
        ]),
      ]);
    },
  );

  void _openAppSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (settingsContext) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('الإعدادات'),
          backgroundColor: Colors.white,
          foregroundColor: deepGreen,
        ),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('إعدادات التطبيق', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: deepGreen)),
          ),
          ListTile(
            leading: const Icon(Icons.record_voice_over, color: green),
            title: const Text('المساعد الصوتي'),
            subtitle: const Text('التحدث والقراءة والاستماع المستمر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _openVoiceAssistant,
          ),
          ListTile(
            leading: const Icon(Icons.text_fields, color: green),
            title: const Text('الخط وحجم الكتابة'),
            subtitle: const Text('Cairo والخطوط الأخرى'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showFontPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active, color: green),
            title: const Text('الإشعارات والأصوات'),
            subtitle: const Text('النغمات والاهتزاز'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _showNotificationPreferences,
          ),
          ListTile(
            leading: const Icon(Icons.refresh, color: green),
            title: const Text('إعادة تسجيل إشعارات الآيفون'),
            subtitle: Text(_pushDiagnostic),
            trailing: const Icon(Icons.chevron_left),
            onTap: _setupPush,
          ),
          ListTile(
            leading: const Icon(Icons.copy_all_outlined, color: green),
            title: const Text('نسخ رمز اختبار الإشعارات (FCM)'),
            subtitle: const Text('لإرسال إشعار تجريبي لهذا الجهاز من Firebase'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              try {
                String? token = _fcmToken;
                if (token == null || token.isEmpty) {
                  if (defaultTargetPlatform == TargetPlatform.iOS) {
                    final apns = await FirebaseMessaging.instance.getAPNSToken();
                    if (apns == null) {
                      if (settingsContext.mounted) {
                        ScaffoldMessenger.of(settingsContext).showSnackBar(
                          const SnackBar(content: Text('رمز APNs غير جاهز. افتح التطبيق وانتظر قليلًا ثم حاول مجددًا.')),
                        );
                      }
                      return;
                    }
                  }
                  token = await FirebaseMessaging.instance.getToken();
                }
                if (token == null || token.isEmpty) {
                  throw StateError('FCM token unavailable');
                }
                await Clipboard.setData(ClipboardData(text: token));
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    const SnackBar(content: Text('تم نسخ رمز FCM. الصقه في Firebase > Test on device. لا تشاركه علنًا.')),
                  );
                }
              } catch (error) {
                if (settingsContext.mounted) {
                  ScaffoldMessenger.of(settingsContext).showSnackBar(
                    SnackBar(content: Text('تعذر الحصول على رمز FCM: $error')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.dashboard_customize, color: green),
            title: const Text('تخصيص الصفحة الرئيسية'),
            subtitle: const Text('ترتيب الأقسام وحجم المربعات وإخفاؤها'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _manageCategories,
          ),
          ListTile(
            leading: const Icon(Icons.system_update_alt, color: green),
            title: const Text('التحقق من تحديث التطبيق'),
            subtitle: const Text('البحث عن أحدث إصدار متاح في المتجر'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => AppUpdateService.checkForUpdates(settingsContext, manual: true),
          ),
          const Divider(),
          FutureBuilder(
            future: AppUpdateService.installedVersion(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              final version = info == null ? '—' : info.version;
              final build = info == null ? '—' : info.buildNumber;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(children: [
                  Text('الإصدار: $version   |   رقم البناء: $build',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54)),
                  const SizedBox(height: 6),
                  const Text('By Saheb Altaai',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: green, fontWeight: FontWeight.w600)),
                ]),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text('يمكن تغيير هذه الخيارات في أي وقت.', style: TextStyle(color: Colors.black54)),
          ),
        ]),
      ),
    ));
  }

  Widget _accountPage() => CharityAccountPage(cartCount: _cartCount, onOpenCart: _openCart);

  Widget _section() {
    final descriptions = [
      '',
      'كن سببًا في سعادة يتيم. الكفالة ليست مالًا فقط، بل هي رعاية واهتمام ومستقبل مشرق.',
      'نوفر لأبنائنا بيئة تعليمية آمنة ومتكاملة لبناء مستقبلهم.',
      'ساهم في دعم برامج الجمعية عبر وسائل تبرع موثوقة.',
      'تابع آخر الأخبار والأنشطة والمبادرات.',
      'صور وفيديوهات أنشطة المدرسة والجمعية.',
      'جمعية التعاون الخيرية — مدرسة الأيتام وكفالتهم.',
    ];
    return ListView(padding: const EdgeInsets.all(18), children: [
      Container(
        height: 180,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [deepGreen, green]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(child: Icon(_icons[page], size: 85, color: Colors.white)),
      ),
      const SizedBox(height: 18),
      Text(names[page], textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 25, color: deepGreen, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      Text(descriptions[page], textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.7)),
      const SizedBox(height: 18),
      if (page == 1) ...[
        _feature(Icons.description_outlined, 'تقرير دوري عن حالة اليتيم'),
        _feature(Icons.auto_stories_outlined, 'متابعة تطوره الدراسي'),
        _feature(Icons.shield_outlined, 'خصوصية وأمان بيانات الأطفال'),
        const SizedBox(height: 8),
        _sponsorshipProducts(),
      ] else if (page == 2) ...[
        _feature(Icons.menu_book, 'مناهج دراسية'),
        _feature(Icons.groups, 'أنشطة طلابية'),
        _feature(Icons.school, 'المرافق والمدرسون'),
        _feature(Icons.photo_library, 'الصور والفيديوهات'),
      ] else if (page == 3) ...[
        if (defaultTargetPlatform == TargetPlatform.iOS) ...[
          const _IosDonationInformation(),
        ] else ...[
          FilledButton.icon(
            onPressed: _openQuickDonation,
            icon: const Icon(Icons.volunteer_activism_outlined),
            label: const Text('تبرع الآن — التبرع السريع'),
          ),
          const SizedBox(height: 16),
          _donationCategories(),
        ],
      ] else if (page == 4) ...[
        _newsFeed(),
      ] else if (page == 6) ...[
        const CharityAboutContent(),
      ] else ...[
        _feature(Icons.info_outline, 'سيظهر المحتوى المعتمد بعد ربط لوحة إدارة الجمعية'),
      ],
    ]);
  }

  Widget _feature(IconData icon, String text) => Card(
    child: ListTile(leading: Icon(icon, color: green), title: Text(text)),
  );
  Widget _disabledAction(String text) => FilledButton(
    onPressed: null, child: Padding(padding: const EdgeInsets.all(10), child: Text(text)),
  );
}

// Informational-only donation section for iOS until the charity's payment
// gateway is configured and the external Safari checkout is verified.
class _IosDonationInformation extends StatelessWidget {
  const _IosDonationInformation();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('برامج التبرعات والمساهمات',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: deepGreen)),
      SizedBox(height: 16),
      Text('تعمل جمعية التعاون الخيرية على دعم الأيتام والتعليم والمبادرات الإنسانية.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.7)),
      SizedBox(height: 12),
      Text('خدمة التبرع الإلكتروني غير متاحة حاليًا عبر تطبيق iPhone. يمكن متابعة أخبار الجمعية وأنشطتها من الأقسام الأخرى.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.7)),
    ],
  );
}

class _CategoryAddField extends StatefulWidget {
  final ValueChanged<String> onAdd;
  const _CategoryAddField({required this.onAdd});

  @override
  State<_CategoryAddField> createState() => _CategoryAddFieldState();
}

class _CategoryAddFieldState extends State<_CategoryAddField> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    widget.onAdd(name);
    _controller.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: TextField(
      controller: _controller,
      maxLength: 50,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(
        labelText: 'اسم التصنيف الجديد',
        hintText: 'مثال: مشاريع الجمعية',
        counterText: '',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    )),
    const SizedBox(width: 8),
    FilledButton.icon(
      onPressed: _submit,
      icon: const Icon(Icons.add),
      label: const Text('إضافة'),
    ),
  ]);
}