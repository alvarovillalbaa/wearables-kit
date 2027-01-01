import SwiftUI
import WebKit
import NaturalLanguage
import UIKit
import CryptoKit

@main @MainActor
struct Companion: App {
    @StateObject private var glasses = Glasses()
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "eyeglasses").accessibilityHidden(true)
                    Text(glasses.status).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                    if glasses.canCancel {
                        Button("Cancelar") { glasses.cancel() }
                    } else if glasses.busy {
                        ProgressView().accessibilityLabel("Operación en curso")
                    } else {
                        Button(glasses.registered ? "Autorizar cámara" : "Vincular") { glasses.register() }
                            .font(.subheadline)
                    }
                }
                .padding(12)
                Divider()
                Journal(glasses: glasses)
            }
            .onOpenURL { url in
                guard let expected = Bundle.main.object(forInfoDictionaryKey: "WearablesScheme") as? String,
                      url.scheme == expected else { return }
                glasses.handle(url)
            }
        }
    }
}

@MainActor
struct Journal: UIViewRepresentable {
    let glasses: Glasses

    func makeCoordinator() -> Bridge { Bridge(glasses: glasses) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default
        let ctl = config.userContentController
        ctl.add(context.coordinator, name: "wearables")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = false
        context.coordinator.page = view
        if let page = context.coordinator.entry,
           let expected = Bundle.main.object(forInfoDictionaryKey: "JournalSHA256") as? String,
           let bytes = try? Data(contentsOf: page, options: .mappedIfSafe),
           SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == expected {
            view.loadFileURL(page, allowingReadAccessTo: page)
        } else {
            view.loadHTMLString("<h2>Falta la interfaz local o ha cambiado. Ejecuta prepare.py y recompila.</h2>", baseURL: nil)
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Bridge) {
        coordinator.cancelCapture()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "wearables")
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }
}

@MainActor
final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    let glasses: Glasses
    weak var page: WKWebView?
    let entry = Bundle.main.url(forResource: "journal", withExtension: "html")
    private var active: JournalRequest?
    private weak var confirmation: UIAlertController?
    private var background: Task<Void, Never>?
    private var downloadInProgress: WKDownload?
    private var downloadURL: URL?
    private let exportLimit = 32 * 1024 * 1024
    private let exportFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("JournalExports", isDirectory: true)
    private lazy var sentence = NLEmbedding.sentenceEmbedding(for: .spanish)
    init(glasses: Glasses) {
        self.glasses = glasses
        super.init()
        // Remove a leftover file if iOS terminated the app while the sheet was open.
        try? FileManager.default.removeItem(at: exportFolder)
        background = Task { @MainActor [weak self] in
            let events = NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification)
            for await _ in events {
                guard !Task.isCancelled else { break }
                self?.cancelCapture()
            }
        }
    }

    isolated deinit { background?.cancel() }

    // Only the exact bundled document, in the main frame, can send commands.
    private func local(_ url: URL?) -> Bool {
        guard let url, let entry, url.isFileURL else { return false }
        return url.standardizedFileURL.path == entry.standardizedFileURL.path
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload {
            let allowed = action.sourceFrame.isMainFrame && local(action.sourceFrame.request.url)
                && local(webView.url) && action.request.url?.scheme == "blob"
                && downloadInProgress == nil && UIApplication.shared.applicationState == .active
            decisionHandler(allowed ? .download : .cancel)
            return
        }
        if action.targetFrame?.isMainFrame == true, local(action.request.url) {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated, let url = action.request.url,
           url.scheme == "https", ["github.com", "es.wikipedia.org"].contains(url.host ?? "") {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction,
                 didBecome download: WKDownload) {
        download.delegate = self
        guard downloadInProgress == nil, local(webView.url),
              navigationAction.shouldPerformDownload, download.isUserInitiated else { return }
        downloadInProgress = download
    }

    private func send(_ name: String, _ detail: [String:Any]) {
        guard let page, local(page.url) else { return }
        // Values are bridged separately. Never interpolate user input into code.
        page.callAsyncJavaScript(
            "window.dispatchEvent(new CustomEvent(eventName, {detail: payload}))",
            arguments:["eventName":name, "payload":detail],
            in: nil, in: .page, completionHandler: nil)
    }

    private func reply(_ name: String, _ request: JournalRequest, _ fields: [String:Any]) {
        guard request.live else { return }
        send(name, request.envelope.merging(fields) { original, _ in original })
    }

    private func fail(_ request: JournalRequest, _ message: String, code: String = "failed") {
        reply("wearables:error", request, ["code": code, "message": message])
    }

    func cancelCapture(code: String = "cancelled") {
        guard let request = active else { return }
        active = nil
        confirmation?.dismiss(animated: false)
        confirmation = nil
        glasses.cancel()
        fail(request, code == "expired" ? "Solicitud caducada." : "Captura cancelada.", code: code)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        cancelCapture()
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === page,
              local(message.frameInfo.request.url), local(page?.url),
              let data = message.body as? [String:Any],
              let app = Bundle.main.object(forInfoDictionaryKey: "JournalID") as? String,
              let request = JournalRequest(data, expectedApp: app) else { return }
        switch request.action {
        case "cancel":
            if request.matches(active) { cancelCapture() }
        case "photo":
            guard active == nil, !glasses.busy else {
                fail(request, "Hay una operación pendiente.", code: "busy"); return
            }
            guard glasses.registered else {
                fail(request, "Vincula las gafas y autoriza la cámara.", code: "unavailable"); return
            }
            guard let controller = page?.window?.rootViewController,
                  controller.presentedViewController == nil,
                  UIApplication.shared.applicationState == .active else {
                fail(request, "Vuelve a la app antes de capturar."); return
            }
            let prompt = UIAlertController(title:"¿Tomar una foto con las gafas?",
                message:"La cámara se encenderá para una captura. Revisa la foto antes de guardarla en este proyecto.",
                preferredStyle:.alert)
            active = request
            confirmation = prompt
            prompt.addAction(UIAlertAction(title:"Cancelar",style:.cancel) { [weak self] _ in
                guard let self, request.matches(self.active) else { return }
                self.confirmation = nil
                self.cancelCapture()
            })
            prompt.addAction(UIAlertAction(title:"Tomar foto",style:.default) { [weak self] _ in
                guard let self, request.matches(self.active) else { return }
                self.confirmation = nil
                guard request.live else { self.cancelCapture(code: "expired"); return }
                self.glasses.capture { [weak self] result in
                    guard let self, request.matches(self.active) else { return }
                    self.active = nil
                    switch result {
                    case .success(let bytes):
                        self.reply("wearables:capture", request, [
                            "id": UUID().uuidString, "source":"meta-dat",
                            "kind":"photo", "occurredAt": ISO8601DateFormatter().string(from: Date()),
                            "asset":"data:image/jpeg;base64," + bytes.base64EncodedString()
                        ])
                    case .failure(let error):
                        self.fail(request, error.localizedDescription,
                                  code: error is CancellationError ? "cancelled" : "failed")
                    }
                }
            })
            controller.present(prompt, animated:true)
            Task { @MainActor [weak self] in
                let remaining = max(0, request.expiresAt - JournalRequest.now)
                try? await Task.sleep(for: .milliseconds(min(30_000, remaining)))
                guard let self, request.matches(self.active) else { return }
                if self.confirmation != nil || !request.live {
                    self.cancelCapture(code: "expired")
                }
            }
            Task { @MainActor [weak self] in
                let remaining = max(0, request.expiresAt - JournalRequest.now)
                try? await Task.sleep(for: .milliseconds(remaining))
                guard let self, request.matches(self.active) else { return }
                self.cancelCapture(code: "expired")
            }
        case "embed":
            guard Bundle.main.object(forInfoDictionaryKey: "AllowEmbeddings") as? Bool == true,
                  let text = data["text"] as? String, text.utf16.count <= 3200 else { return }
            if let sentence, let vector = sentence.vector(for:text), vector.allSatisfy({ $0.isFinite }) {
                reply("wearables:embedding", request, [
                    "provider":"apple-natural-language", "model":"apple-es-\(sentence.revision)",
                    "dimensions":vector.count, "vector":vector
                ])
            } else {
                reply("wearables:embedding", request, ["unavailable":true])
            }
        default: break
        }
    }

    // WebKit confirmation is needed for destructive actions in the workshop.
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard local(webView.url), frame.isMainFrame, let presenter = page?.window?.rootViewController,
              presenter.presentedViewController == nil else { completionHandler(false); return }
        let dialog = UIAlertController(title:nil, message:String(message.prefix(420)), preferredStyle:.alert)
        dialog.addAction(UIAlertAction(title:"Cancelar", style:.cancel) { _ in completionHandler(false) })
        dialog.addAction(UIAlertAction(title:"Aceptar", style:.default) { _ in completionHandler(true) })
        presenter.present(dialog, animated:true)
    }
}

// Accept only the local JSON blobs produced by each journal's Export action.
// Neither a path supplied by the page nor a remote download can reach the share sheet.
extension Bridge: WKDownloadDelegate {
    private struct Header: Decodable { let schema: String }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard downloadInProgress === download else { completionHandler(nil); return }
        guard response.url?.scheme == "blob", response.mimeType?.lowercased() == "application/json",
              response.expectedContentLength <= Int64(exportLimit),
              UIApplication.shared.applicationState == .active else {
            completionHandler(nil)
            exportFailed()
            return
        }
        do {
            try FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete])
            let url = exportFolder.appendingPathComponent(UUID().uuidString + ".json")
            downloadURL = url
            completionHandler(url)
        } catch {
            completionHandler(nil)
            exportFailed()
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard downloadInProgress === download else { return }
        guard let url = downloadURL,
              let expected = Bundle.main.object(forInfoDictionaryKey: "ExportSchemas") as? [String],
              !expected.isEmpty,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= exportLimit,
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              let header = try? JSONDecoder().decode(Header.self, from: bytes),
              expected.contains(header.schema),
              local(page?.url), UIApplication.shared.applicationState == .active,
              let presenter = page?.window?.rootViewController,
              presenter.presentedViewController == nil else { exportFailed(); return }
        downloadInProgress = nil
        downloadURL = nil
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = presenter.view
        sheet.popoverPresentationController?.sourceRect = presenter.view.bounds
        sheet.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: url)
        }
        presenter.present(sheet, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard downloadInProgress === download else { return }
        exportFailed()
    }

    private func exportFailed() {
        if let downloadURL { try? FileManager.default.removeItem(at: downloadURL) }
        downloadURL = nil
        downloadInProgress = nil
        guard UIApplication.shared.applicationState == .active,
              let presenter = page?.window?.rootViewController,
              presenter.presentedViewController == nil else { return }
        let dialog = UIAlertController(title: "No se pudo exportar",
            message: "Comprueba el espacio disponible. El límite es de 32 MiB por archivo JSON.",
            preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "Cerrar", style: .default))
        presenter.present(dialog, animated: true)
    }
}
