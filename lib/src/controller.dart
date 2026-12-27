import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'settings.dart';

/// Owns the widget WebView. Keep one instance for the app lifetime so the
/// conversation and unread count survive opening/closing the panel.
class HubChatController extends ChangeNotifier {
  HubChatController({required this.widgetKey, this.baseUrl = hubChatDefaultBaseUrl}) {
    _webView = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xfff4f6fa))
      ..addJavaScriptChannel('HubChatBridge', onMessageReceived: (message) => _onBridge(message.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _ready = false,
        onWebResourceError: (error) {
          // Not loaded after all (e.g. offline): the next open() tries again.
          if ((error.isForMainFrame ?? false) && !_ready) _loaded = false;
        },
        onNavigationRequest: _onNavigation,
      ));

    final platform = _webView.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
      platform.setOnShowFileSelector(_pickFiles);
    }
  }

  final String widgetKey;
  final String baseUrl;
  late final WebViewController _webView;

  HubChatSettings? settings;
  bool isOpen = false;
  int unread = 0;
  bool _loaded = false;

  /// True once the page listens for messages; anything sent earlier would be lost.
  bool _ready = false;
  bool _disposed = false;
  Timer? _preload;

  /// Called for every event from the widget: ready, close, unread.
  void Function(Map<String, dynamic> event)? onEvent;

  /// Called for links to other sites and apps (Telegram, phone, mail...). Open them with
  /// `url_launcher`, for example. Without it they open inside the panel.
  void Function(Uri uri)? onExternalLink;

  WebViewController get webView => _webView;

  Future<void> initialize() async {
    final fetched = await HubChatSettings.fetch(baseUrl, widgetKey);
    if (_disposed) return;
    settings = fetched;
    notifyListeners();
    _preload = Timer(const Duration(milliseconds: 2500), load);
  }

  /// Loads the widget page (also done on idle, like widget.js, so unread messages arrive while closed).
  void load() {
    if (_loaded) return;
    _loaded = true;
    _webView.loadRequest(Uri.parse('$baseUrl/widget/$widgetKey'));
  }

  void open() {
    load();
    isOpen = true;
    unread = 0;
    _command('open');
    notifyListeners();
  }

  void close() {
    isOpen = false;
    _command('closed');
    notifyListeners();
  }

  Map<String, String>? _screen;

  /// Tells operators which app screen the user is on (shown next to the chat and in
  /// the panel's visit stats). Call it from your router/navigator observer.
  void setScreen(String name, {String? title}) {
    final path = name.trim().replaceAll(RegExp(r'^/+'), '');
    if (path.isEmpty) return;
    _screen = {'url': 'app://screen/${Uri.encodeFull(path)}', 'title': title ?? name};
    _sendScreen();
  }

  Map<String, dynamic>? _identity;
  bool _pendingLogout = false;

  /// Identifies the logged-in user (name, mobile, email, national_code, …, `custom`
  /// and the server-made `signature`). See https://hubchat.ir/docs/widget-identify
  void identify(Map<String, dynamic> user) {
    _identity = Map<String, dynamic>.from(user);
    load();
    _sendIdentity();
  }

  /// Call on sign-out: the chat of this user is cleared from the device.
  void logout() {
    _identity = null;
    _pendingLogout = true;
    load();
    _sendIdentity();
  }

  void _sendIdentity() {
    if (!_ready) return;
    if (_pendingLogout) {
      _pendingLogout = false;
      _webView.runJavaScript("window.postMessage({source:'hubchat-loader',type:'logout'},'*');").catchError((_) {});
    }
    final user = _identity;
    if (user == null) return;
    final payload = jsonEncode({'source': 'hubchat-loader', 'type': 'identify', 'user': user});
    _webView.runJavaScript("window.postMessage($payload,'*');").catchError((_) {});
  }

  void _sendScreen() {
    final screen = _screen;
    if (screen == null || !_ready) return;
    final payload = jsonEncode({'source': 'hubchat-loader', 'type': 'page', ...screen});
    _webView.runJavaScript("window.postMessage($payload,'*');").catchError((_) {});
  }

  void _command(String type) {
    if (!_ready) return;
    _webView.runJavaScript("window.postMessage({source:'hubchat-loader',type:'$type'},'*');").catchError((_) {});
  }

  NavigationDecision _onNavigation(NavigationRequest request) {
    final open = onExternalLink;
    final uri = Uri.tryParse(request.url);
    if (open == null || uri == null || !request.isMainFrame || uri.scheme == 'about' || uri.host == Uri.parse(baseUrl).host) {
      return NavigationDecision.navigate;
    }
    open(uri);
    return NavigationDecision.prevent;
  }

  void _onBridge(String raw) {
    if (_disposed) return;
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (data['source'] != 'hubchat') return;

    switch (data['type']) {
      case 'close':
        close();
      case 'ready':
        _ready = true;
        _sendScreen();
        _sendIdentity();
        if (isOpen) _command('open');
      case 'unread':
        if (!isOpen) {
          unread = (data['count'] as num?)?.toInt() ?? unread + 1;
          notifyListeners();
        }
    }
    onEvent?.call(data);
  }

  Future<List<String>> _pickFiles(FileSelectorParams params) async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: params.mode == FileSelectorMode.openMultiple);
    return result?.files.where((f) => f.path != null).map((f) => Uri.file(File(f.path!).path).toString()).toList() ?? [];
  }

  @override
  void dispose() {
    _disposed = true;
    _preload?.cancel();
    super.dispose();
  }
}
