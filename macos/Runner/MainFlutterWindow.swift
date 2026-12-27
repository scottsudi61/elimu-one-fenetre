import Cocoa
import FlutterMacOS
import PDFKit
import WebKit
import webview_flutter_wkwebview

class MainFlutterWindow: NSWindow {
  private let browser = Browser()

  override func awakeFromNib() {
    let flutter = FlutterViewController()
    contentViewController = flutter
    let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size
    setContentSize(
      NSSize(width: min(1280, screen?.width ?? 1280), height: min(720, screen?.height ?? 720)))
    contentMinSize = NSSize(width: 640, height: 480)
    center()
    setFrameAutosaveName("ELIMU One")

    RegisterGeneratedPlugins(registry: flutter)
    FlutterMethodChannel(name: "elimu/pages", binaryMessenger: flutter.engine.binaryMessenger)
      .setMethodCallHandler { [browser] call, result in
        guard let arguments = call.arguments as? [String: Any],
          let id = arguments["id"] as? Int64, let script = arguments["script"] as? String,
          let page = FWFWebViewFlutterWKWebViewExternalAPI.webView(
            forIdentifier: id, withPluginRegistry: flutter)
        else {
          return result(FlutterError(code: "page", message: "Page introuvable", details: nil))
        }
        browser.adopt(page, script: script)
        result(nil)
      }
    super.awakeFromNib()
  }

  @objc func printPage(_ sender: Any?) {
    browser.printVisiblePage()
  }
}

/// What a browser does and WKWebView leaves to the application:
/// dialogs, file choice, camera, downloads and printing.
private class Browser: NSObject, WKUIDelegate, WKNavigationDelegate, WKDownloadDelegate,
  WKScriptMessageHandler
{
  private let pages = NSHashTable<WKWebView>.weakObjects()
  private var downloads: [WKDownload: URL] = [:]

  /// window.print(), in the page and in the PDF shown inside it (receipts).
  private static let printing = """
    (() => {
      const print = (address) => webkit.messageHandlers.elimuPrint.postMessage(address);
      window.print = () => print('');
      document.addEventListener('load', ({ target }) => {
        if (target.tagName !== 'IFRAME') return;
        try { target.contentWindow.print = () => print(target.src); } catch (_) {}
      }, true);
    })();
    """

  func adopt(_ page: WKWebView, script: String) {
    pages.add(page)
    page.uiDelegate = self
    page.navigationDelegate = self
    let content = page.configuration.userContentController
    content.add(self, name: "elimuPrint")
    content.addUserScript(
      WKUserScript(source: Self.printing, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    content.addUserScript(
      WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
  }

  // MARK: Dialogs

  func webView(
    _ page: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void
  ) {
    ask(page, message, cancel: false) { _ in completionHandler() }
  }

  func webView(
    _ page: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void
  ) {
    ask(page, message, cancel: true, then: completionHandler)
  }

  private func ask(
    _ page: WKWebView, _ message: String, cancel: Bool, then: @escaping (Bool) -> Void
  ) {
    let alert = NSAlert()
    alert.messageText = message
    alert.addButton(withTitle: "OK")
    if cancel { alert.addButton(withTitle: "Annuler") }
    guard let window = page.window else { return then(false) }
    alert.beginSheetModal(for: window) { then($0 == .alertFirstButtonReturn) }
  }

  func webView(
    _ page: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void
  ) {
    guard let window = page.window else { return completionHandler(nil) }
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.canChooseDirectories = parameters.allowsDirectories
    panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) }
  }

  /// The only site shown is ours: camera for the QR codes and the photos.
  func webView(
    _ page: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
    decisionHandler: @escaping (WKPermissionDecision) -> Void
  ) {
    decisionHandler(origin.host == "127.0.0.1" ? .grant : .deny)
  }

  // MARK: Downloads

  func webView(
    _ page: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    decisionHandler(action.shouldPerformDownload ? .download : .allow)
  }

  func webView(
    _ page: WKWebView, decidePolicyFor navigation: WKNavigationResponse,
    decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
  ) {
    let disposition = (navigation.response as? HTTPURLResponse)?
      .value(forHTTPHeaderField: "Content-Disposition")?.lowercased()
    let attached = disposition?.hasPrefix("attachment") ?? false
    decisionHandler(attached || !navigation.canShowMIMEType ? .download : .allow)
  }

  func webView(
    _ page: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload
  ) {
    download.delegate = self
  }

  func webView(
    _ page: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload
  ) {
    download.delegate = self
  }

  func download(
    _ download: WKDownload, decideDestinationUsing response: URLResponse,
    suggestedFilename name: String, completionHandler: @escaping (URL?) -> Void
  ) {
    let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    let wanted = folder.appendingPathComponent(name)
    var file = wanted
    var copy = 2
    while FileManager.default.fileExists(atPath: file.path) {
      let title = "\(wanted.deletingPathExtension().lastPathComponent) (\(copy))"
      file = folder.appendingPathComponent(title).appendingPathExtension(wanted.pathExtension)
      copy += 1
    }
    downloads[download] = file
    completionHandler(file)
  }

  func downloadDidFinish(_ download: WKDownload) {
    guard let file = downloads.removeValue(forKey: download) else { return }
    NSWorkspace.shared.activateFileViewerSelecting([file])
  }

  func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
    downloads.removeValue(forKey: download)
    let alert = NSAlert(error: error)
    alert.messageText = "Le téléchargement a échoué."
    alert.runModal()
  }

  // MARK: Printing

  func userContentController(
    _ content: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard let page = message.webView, let address = message.body as? String else { return }
    if let file = URL(string: address), file.scheme != nil {
      printFile(file, of: page)
    } else {
      printWeb(page)
    }
  }

  func printVisiblePage() {
    guard let page = pages.allObjects.first(where: { $0.window != nil }) else { return }
    page.evaluateJavaScript("document.contentType") { type, _ in
      if type as? String == "application/pdf", let file = page.url {
        self.printFile(file, of: page)
      } else {
        self.printWeb(page)
      }
    }
  }

  private func printWeb(_ page: WKWebView) {
    let operation = page.printOperation(with: .shared)
    operation.view?.frame = page.bounds  // without a size the sheets come out blank
    show(operation, of: page)
  }

  private func printFile(_ file: URL, of page: WKWebView) {
    page.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
      var request = URLRequest(url: file)
      request.allHTTPHeaderFields = HTTPCookie.requestHeaderFields(with: cookies)
      URLSession.shared.dataTask(with: request) { data, _, _ in
        DispatchQueue.main.async {
          if let data = data,
            let operation = PDFDocument(data: data)?.printOperation(
              for: .shared, scalingMode: .pageScaleDownToFit, autoRotate: true)
          {
            self.show(operation, of: page)
          } else {
            self.printWeb(page)
          }
        }
      }.resume()
    }
  }

  private func show(_ operation: NSPrintOperation, of page: WKWebView) {
    guard let window = page.window else { return }
    operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
  }
}
