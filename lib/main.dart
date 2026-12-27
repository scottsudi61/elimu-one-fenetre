import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import 'package:webview_win_floating/webview_win_floating.dart';

const _navy = Color(0xFF002858);
const _port = 48731; // fixed: the browser storage (theme…) belongs to one address
const _portTaken = 2; // exit code of desktop/main.py
final _site = Uri.parse('http://127.0.0.1:$_port/');
final _syncPage = _site.resolve('synchronisation/');
const _mac = MethodChannel('elimu/pages'); // macos/Runner/MainFlutterWindow.swift

/// target="_blank" and window.open() become a second page over the first one.
const _newPages = '''
(() => {
  if (window.__elimu) return;
  window.__elimu = true;
  const open = (url) => Elimu.postMessage(new URL(url, location.href).href);
  window.open = (url) => { if (url) open(url); return null; };
  document.addEventListener('click', (event) => {
    const link = event.target.closest?.('a[target="_blank"]');
    if (link && link.href) { event.preventDefault(); open(link.href); }
  }, true);
})();
''';

void main() => runApp(
  MaterialApp(
    title: 'ELIMU One',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _navy)),
    home: const Shell(),
  ),
);

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _http = HttpClient()..findProxy = (_) => 'DIRECT';
  final _pages = <WebViewController>[];
  var _status = '';
  String? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    int? exitCode;
    try {
      final engine = await Process.start(_enginePath, ['--port', '$_port', '--avec', '$pid']);
      unawaited(engine.stdout.drain<void>());
      unawaited(engine.stderr.drain<void>());
      unawaited(engine.exitCode.then((code) => exitCode = code));
    } on ProcessException catch (error) {
      setState(() => _failure = error.message);
      return;
    }
    while (mounted && exitCode == null) {
      final status = await _askEngine();
      if (!mounted) return;
      if (status != null) {
        setState(() {
          _status = status;
          if (_pages.isEmpty) _open(_site);
        });
      }
      await Future<void>.delayed(
        _pages.isEmpty ? const Duration(milliseconds: 300) : const Duration(seconds: 3),
      );
    }
    if (!mounted) return;
    setState(
      () => _failure = exitCode == _portTaken
          ? 'ELIMU One est déjà ouvert sur cet ordinateur, peut-être dans une autre session.'
          : "Le moteur s'est arrêté. Fermez puis rouvrez l'application.\n"
                'Le détail est dans $_dataFolder${Platform.pathSeparator}elimu.log',
    );
  }

  /// The state of the synchronisation, or null while the engine is not ready.
  Future<String?> _askEngine({bool syncNow = false}) async {
    try {
      final request = await _http.openUrl(syncNow ? 'POST' : 'GET', _syncPage.resolve('etat/'));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return response.statusCode == 200 ? (jsonDecode(body) as Map)['etat'] as String : null;
    } on IOException {
      return null;
    }
  }

  void _open(Uri address) {
    final page = WebViewController.fromPlatformCreationParams(
      Platform.isMacOS
          ? const PlatformWebViewControllerCreationParams()
          : WindowsWebViewControllerCreationParams(userDataFolder: '$_dataFolder\\navigateur'),
      // The only site shown is ours: camera for the QR codes and the photos.
      onPermissionRequest: (request) => request.grant(),
    );
    page
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'Elimu',
        onMessageReceived: (message) {
          final target = Uri.parse(message.message);
          if (target.origin == _site.origin) setState(() => _open(target));
        },
      );
    if (page.platform case final WebKitWebViewController webKit) {
      unawaited(
        _mac
            .invokeMethod<void>('adopt', {'id': webKit.webViewIdentifier, 'script': _newPages})
            .then((_) => page.loadRequest(address)),
      );
    } else {
      page
        ..setNavigationDelegate(
          NavigationDelegate(onPageFinished: (_) => page.runJavaScript(_newPages)),
        )
        ..loadRequest(address);
    }
    _pages.add(page);
  }

  Future<void> _syncNow() async {
    final status = await _askEngine(syncNow: true);
    if (mounted && status != null) setState(() => _status = status);
  }

  void _showSyncPage() {
    setState(() => _pages.length = 1);
    _pages.first.loadRequest(_syncPage);
  }

  @override
  Widget build(BuildContext context) {
    if (_failure != null || _pages.isEmpty) return _Welcome(failure: _failure);
    return Scaffold(
      // The web page is a native window: nothing of Flutter can be drawn over it.
      body: Column(
        children: [
          Material(
            color: const Color(0xFFF3F4F6),
            child: SizedBox(
              height: 32,
              child: Row(
                children: [
                  if (_pages.length > 1)
                    _BarButton('✕  Fermer cette page', () => setState(_pages.removeLast)),
                  _BarButton('Synchroniser maintenant', _syncNow),
                  _BarButton('État et réglages', _showSyncPage),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        _status,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF374151)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: WebViewWidget(key: ObjectKey(_pages.last), controller: _pages.last),
          ),
        ],
      ),
    );
  }
}

/// Same folder as data_dir() in desktop/main.py.
final _dataFolder =
    Platform.environment['ELIMU_DATA_DIR'] ??
    (Platform.isMacOS
        ? '${Platform.environment['HOME']}/Library/Application Support/ELIMU One'
        : '${Platform.environment['LOCALAPPDATA']}\\ELIMU One');

/// One engine on Windows, one per processor in the Mac application.
String get _enginePath {
  final folder = File(Platform.resolvedExecutable).parent;
  if (!Platform.isMacOS) return '${folder.path}\\moteur\\moteur.exe';
  final processor = Abi.current() == Abi.macosArm64 ? 'arm64' : 'x86_64';
  return '${folder.parent.path}/Resources/moteur-$processor/moteur';
}

class _BarButton extends StatelessWidget {
  const _BarButton(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xFF111827),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: const RoundedRectangleBorder(),
      textStyle: const TextStyle(fontSize: 12),
    ),
    child: Text(label),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({this.failure});

  final String? failure;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 24,
        children: [
          Image.asset('assets/logo.png', height: 120),
          if (failure == null)
            const SizedBox(width: 160, child: LinearProgressIndicator())
          else
            SelectableText(failure!, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
