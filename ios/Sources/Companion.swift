import SwiftUI
import WebKit
import NaturalLanguage
import UIKit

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
        if let page = context.coordinator.entry {
            view.loadFileURL(page, allowingReadAccessTo: page)
        } else {
            view.loadHTMLString("<h2>Falta la interfaz local. Ejecuta prepare.py y recompila.</h2>", baseURL: nil)
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Bridge) {
        coordinator.glasses.cancel()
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
    private var waiting = false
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
    }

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

    private func fail(_ message: String) {
        send("wearables:error", ["message":message])
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === page,
              local(message.frameInfo.request.url), local(page?.url),
              let data = message.body as? [String:Any],
              let command = data["action"] as? String else { return }
        switch command {
        case "photo":
            guard !waiting, !glasses.busy else { fail("Hay una operación pendiente."); return }
            guard glasses.registered else { fail("Vincula las gafas y autoriza la cámara."); return }
            guard let controller = page?.window?.rootViewController,
                  controller.presentedViewController == nil,
                  UIApplication.shared.applicationState == .active else {
                fail("Vuelve a la app antes de capturar."); return
            }
            let prompt = UIAlertController(title:"¿Tomar una foto con las gafas?",
                message:"La cámara se encenderá para una captura. Revisa la foto antes de guardarla en este proyecto.",
                preferredStyle:.alert)
            waiting = true
            prompt.addAction(UIAlertAction(title:"Cancelar",style:.cancel) { [weak self] _ in
                self?.waiting = false
                self?.fail("Captura cancelada.")
            })
            prompt.addAction(UIAlertAction(title:"Tomar foto",style:.default) { [weak self] _ in
                guard let self else { return }
                self.waiting = false
                self.glasses.capture { [weak self] result in
                    guard let self else { return }
                    switch result {
                    case .success(let bytes):
                        self.send("wearables:capture", [
                            "id": UUID().uuidString, "source":"meta-dat",
                            "kind":"photo", "occurredAt": ISO8601DateFormatter().string(from: Date()),
                            "asset":"data:image/jpeg;base64," + bytes.base64EncodedString()
                        ])
                    case .failure(let error): self.fail(error.localizedDescription)
                    }
                }
            })
            controller.present(prompt, animated:true)
            Task { @MainActor [weak prompt, weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard let self, self.waiting, let prompt, prompt.presentingViewController != nil else { return }
                self.waiting = false
                prompt.dismiss(animated: true)
                self.fail("Se agotó el tiempo de confirmación.")
            }
        case "embed":
            guard Bundle.main.object(forInfoDictionaryKey: "AllowEmbeddings") as? Bool == true,
                  let id = data["request"] as? String, UUID(uuidString:id) != nil,
                  let text = data["text"] as? String, text.count <= 3200 else { return }
            if let sentence, let vector = sentence.vector(for:text), vector.allSatisfy({ $0.isFinite }) {
                send("wearables:embedding", ["request":id, "model":"apple-es-\(sentence.revision)", "vector":vector])
            } else {
                send("wearables:embedding", ["request":id, "unavailable":true])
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
              let expected = Bundle.main.object(forInfoDictionaryKey: "ExportSchema") as? String,
              !expected.isEmpty,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= exportLimit,
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              let header = try? JSONDecoder().decode(Header.self, from: bytes),
              header.schema == expected,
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
