import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hubchat/hubchat.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Records what the SDK sends to the page and lets a test play the page's part.
class FakeWebViewPlatform extends WebViewPlatform {
  late FakeController controller;
  late FakeNavigation navigation;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) => controller = FakeController(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) => navigation = FakeNavigation(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => FakeWidget(params);
}

class FakeController extends PlatformWebViewController {
  FakeController(super.params) : super.implementation();

  final scripts = <String>[];
  int loads = 0;
  late void Function(JavaScriptMessage) _onMessage;

  void emit(String type) => _onMessage(JavaScriptMessage(message: '{"source":"hubchat","type":"$type"}'));

  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async => _onMessage = params.onMessageReceived;
  @override
  Future<void> loadRequest(LoadRequestParams params) async => loads++;
  @override
  Future<void> runJavaScript(String javaScript) async => scripts.add(javaScript);
}

class FakeNavigation extends PlatformNavigationDelegate {
  FakeNavigation(super.params) : super.implementation();

  late PageEventCallback pageStarted;
  late WebResourceErrorCallback resourceError;
  late NavigationRequestCallback navigationRequest;

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async => pageStarted = callback;
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async => resourceError = callback;
  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback callback) async => navigationRequest = callback;
}

class FakeWidget extends PlatformWebViewWidget {
  FakeWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  late FakeWebViewPlatform platform;
  late HubChatController chat;

  setUp(() {
    WebViewPlatform.instance = platform = FakeWebViewPlatform();
    chat = HubChatController(widgetKey: 'hc_test')..settings = HubChatSettings(color: Colors.blue, position: 'left');
  });

  test('a logout made before the page is ready is delivered, ahead of the next user', () {
    chat.identify({'name': 'A'});
    chat.logout();
    chat.identify({'name': 'B'});
    expect(platform.controller.scripts, isEmpty);

    platform.controller.emit('ready');
    expect(platform.controller.scripts, hasLength(2));
    expect(platform.controller.scripts.first, contains('logout'));
    expect(platform.controller.scripts.last, contains('"name":"B"'));
  });

  test('a page that failed to load is loaded again on the next open', () {
    chat.load();
    platform.navigation.resourceError(const WebResourceError(errorCode: -2, description: 'offline', isForMainFrame: true));
    chat.open();
    expect(platform.controller.loads, 2);
  });

  test('external links go to onExternalLink when it is set', () async {
    const link = NavigationRequest(url: 'https://t.me/shop', isMainFrame: true);
    expect(await platform.navigation.navigationRequest(link), NavigationDecision.navigate);

    final opened = <Uri>[];
    chat.onExternalLink = opened.add;
    expect(await platform.navigation.navigationRequest(link), NavigationDecision.prevent);
    expect(await platform.navigation.navigationRequest(const NavigationRequest(url: 'https://widget.hubchat.ir/widget/hc_test', isMainFrame: true)), NavigationDecision.navigate);
    expect(opened.single.host, 't.me');
  });

  test('events after dispose are ignored', () {
    chat.dispose();
    platform.controller.emit('unread');
  });

  testWidgets('Android back closes the panel first, then the page behind it', (tester) async {
    final handlesBack = <bool>[];
    var exits = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') handlesBack.add(call.arguments as bool);
      if (call.method == 'SystemNavigator.pop') exits++;
      return null;
    });
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (context, child) => HubChat(controller: chat, child: child!),
      home: const Text('home'),
    ));

    chat.open();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(chat.isOpen, isFalse);
    expect(exits, 0);

    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('second')));
    await tester.pumpAndSettle();
    chat.open();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(chat.isOpen, isFalse);
    expect(find.text('second'), findsOneWidget);

    // Closed with its own button: no leftover entry swallows the next back press.
    chat.open();
    await tester.pumpAndSettle();
    platform.controller.emit('close');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);

    await tester.binding.handlePopRoute();
    expect(exits, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
