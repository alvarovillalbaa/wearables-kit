import Combine
import Foundation
import UIKit
import MWDATCore
import MWDATCamera

/// One user request owns one session. No microphone, library writes, automatic
/// retries or camera reactivation when the host returns from the background.
@MainActor
final class Glasses: ObservableObject {
    @Published private(set) var status = "Vincula las gafas en Meta AI."
    @Published private(set) var busy = false
    @Published private(set) var registered = false

    private struct Failure: LocalizedError {
        let message: String
        init(_ text: String) { message = text }
        var errorDescription: String? { message }
    }

    // Some hosts reconstruct their scene after an external URL callback.
    // Configure the process-wide DAT singleton once, even in that case.
    private static let configuration: Result<any WearablesInterface, Error> = Result {
        try Wearables.configure()
        return Wearables.shared
    }

    private var sdk: (any WearablesInterface)?
    private var selector: AutoDeviceSelector?
    private var registrationUpdates: Task<Void, Never>?
    private var backgroundUpdates: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var drain: Task<Void, Never>?

    private var operation: UUID?
    private var reply: ((Result<Data, Error>) -> Void)?
    var canCancel: Bool { reply != nil }
    private var session: DeviceSession?
    private var camera: MWDATCamera.Camera?
    private var listeners: ListenerTokenBag?
    private var shutterSent = false

    init() {
        do {
            let client = try Self.configuration.get()
            sdk = client
            selector = AutoDeviceSelector(wearables: client)
            updateRegistration(client.registrationState)
            registrationUpdates = Task { @MainActor [weak self] in
                for await state in client.registrationStateStream() {
                    guard !Task.isCancelled else { break }
                    self?.updateRegistration(state)
                }
            }
            backgroundUpdates = Task { @MainActor [weak self] in
                let events = NotificationCenter.default.notifications(
                    named: UIApplication.didEnterBackgroundNotification
                )
                for await _ in events {
                    guard !Task.isCancelled else { break }
                    self?.cancel()
                }
            }
        } catch {
            status = "No se pudo configurar Meta DAT. " + error.localizedDescription
        }
    }

    isolated deinit {
        registrationUpdates?.cancel()
        backgroundUpdates?.cancel()
        pending?.cancel()
        deadline?.cancel()
        drain?.cancel()
        listeners?.clear()
        camera?.stop()
        session?.stop()
        reply?(.failure(CancellationError()))
    }

    private func updateRegistration(_ state: RegistrationState) {
        let changed = registered != (state == .registered)
        registered = state == .registered
        if !registered, reply != nil, let id = operation {
            finish(id, .failure(Failure("Se ha perdido la vinculación a Meta AI.")))
            return
        }
        if !changed && busy { return }
        switch state {
        case .unavailable: status = "Comprueba la instalación de Meta AI y la compatibilidad."
        case .available: status = "Vincula las gafas en Meta AI."
        case .registering: status = "Completa la vinculación en Meta AI."
        case .registered: status = "Gafas vinculadas. Comprueba el permiso de cámara."
        @unknown default: status = "Comprueba la vinculación en Meta AI."
        }
    }

    /// The account link and camera grant are separate, explicit taps. Both
    /// redirects can background the app and neither takes a photo.
    func register() {
        guard !busy, let sdk, UIApplication.shared.applicationState == .active else { return }
        if sdk.registrationState == .registering {
            status = "Completa la vinculación en Meta AI."
            return
        }
        let linking = sdk.registrationState != .registered
        let id = begin(timeout: 100)
        status = linking ? "Abriendo Meta AI…" : "Comprobando permiso de cámara…"
        pending = Task { @MainActor [weak self] in
            guard self?.operation == id, !Task.isCancelled else { return }
            do {
                if linking {
                    try await sdk.startRegistration()
                    guard let self, self.operation == id else { return }
                    self.clearOperation()
                    self.updateRegistration(sdk.registrationState)
                    return
                }
                var permission = try await sdk.checkPermissionStatus(.camera)
                guard self?.operation == id else { return }
                if permission != .granted {
                    guard UIApplication.shared.applicationState == .active else {
                        throw Failure("Vuelve a la app para autorizar la cámara.")
                    }
                    permission = try await sdk.requestPermission(.camera)
                }
                guard let self, self.operation == id else { return }
                self.clearOperation()
                self.status = permission == .granted && sdk.registrationState == .registered
                    ? "Cámara autorizada. Solicita una foto desde tu proyecto."
                    : "Cámara sin permiso. Revisa los ajustes de Meta AI."
            } catch {
                self?.failAuthorization(id, error.localizedDescription)
            }
        }
    }

    func handle(_ url: URL) {
        guard let sdk,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.contains(where: { $0.name == "metaWearablesAction" })
        else { return }
        let callbackID = operation
        Task { @MainActor [weak self] in
            do {
                _ = try await sdk.handleUrl(url)
                // Registration state comes from the SDK, never the incoming URL.
            } catch {
                guard let self, self.operation == callbackID, self.reply == nil else { return }
                if let callbackID { self.failAuthorization(callbackID, error.localizedDescription) }
                else { self.status = "Enlace de Meta AI rechazado. " + error.localizedDescription }
            }
        }
    }

    func capture(_ completion: @escaping (Result<Data, Error>) -> Void) {
        guard !busy else {
            completion(.failure(Failure("Hay una operación de gafas en curso.")))
            return
        }
        guard let sdk, registered, sdk.registrationState == .registered else {
            completion(.failure(Failure("Primero vincula las gafas con Meta AI.")))
            return
        }
        guard UIApplication.shared.applicationState == .active else {
            completion(.failure(Failure("Abre el proyecto en primer plano.")))
            return
        }
        let id = begin(timeout: 35)
        reply = completion
        status = "Comprobando el acceso a la cámara…"
        pending = Task { @MainActor [weak self] in
            do {
                guard self?.operation == id else { return }
                let permission = try await sdk.checkPermissionStatus(.camera)
                guard let self, self.operation == id else { return }
                guard permission == .granted else {
                    throw Failure("Autoriza la cámara antes de pedir la foto.")
                }
                try self.connect(id, client: sdk)
            } catch {
                self?.finish(id, .failure(error))
            }
        }
    }

    /// A handoff to Meta AI must be allowed to finish. Only photo operations
    /// own a reply and may open a session.
    func cancel() {
        if let id = operation, reply != nil {
            finish(id, .failure(CancellationError()))
        }
    }

    private func connect(_ id: UUID, client: any WearablesInterface) throws {
        guard UIApplication.shared.applicationState == .active,
              client.registrationState == .registered,
              let selector, !client.devices.isEmpty else {
            throw Failure("Ponte las gafas y comprueba la conexión en Meta AI.")
        }
        status = "Conectando con las gafas…"
        let active = try client.createSession(deviceSelector: selector)
        let bag = ListenerTokenBag()
        session = active
        listeners = bag
        active.errorPublisher.listen { [weak self] issue in
            Task { @MainActor in self?.finish(id, .failure(issue)) }
        }.store(in: bag)
        active.statePublisher.listen { [weak self] state in
            Task { @MainActor in
                guard let self, self.operation == id else { return }
                switch state {
                case .started:
                    do { try self.openCamera(id) }
                    catch { self.finish(id, .failure(error)) }
                case .paused, .stopped:
                    self.finish(id, .failure(Failure("Sesión interrumpida. Revisa las gafas.")))
                default: break
                }
            }
        }.store(in: bag)
        try active.start()
    }

    private func openCamera(_ id: UUID) throws {
        guard camera == nil else { return }
        guard UIApplication.shared.applicationState == .active,
              let session, session.state == .started, let bag = listeners else {
            throw Failure("La sesión de cámara ya no está activa.")
        }
        let settings = StreamConfiguration(videoCodec: .hvc1, resolution: .high, frameRate: 7)
        guard let sensor = try session.addCamera(config: settings) else {
            throw Failure("La cámara no está disponible en estas gafas.")
        }
        camera = sensor
        status = "Abriendo la cámara para una foto…"
        let feed = sensor.stream
        feed.errorPublisher.listen { [weak self] issue in
            Task { @MainActor in self?.finish(id, .failure(issue)) }
        }.store(in: bag)
        feed.photoDataPublisher.listen { [weak self] photo in
            let bytes = photo.data
            Task { @MainActor in self?.receive(bytes, id: id) }
        }.store(in: bag)
        feed.statePublisher.listen { [weak self] state in
            Task { @MainActor in
                guard let self, self.operation == id else { return }
                switch state {
                case .streaming: self.takePhoto(id)
                case .paused: self.cancel()
                case .stopped:
                    // DAT may initially publish the state preceding start().
                    if self.camera?.stream.state == .stopped {
                        self.finish(id, .failure(Failure("Se cerró la cámara antes de recibir la foto.")))
                    }
                default: break
                }
            }
        }.store(in: bag)
        feed.start()
    }

    private func takePhoto(_ id: UUID) {
        guard operation == id, !shutterSent else { return }
        guard UIApplication.shared.applicationState == .active,
              sdk?.registrationState == .registered,
              let camera, camera.stream.state == .streaming else { cancel(); return }
        shutterSent = true
        status = "Recibiendo la foto…"
        if !camera.stream.capturePhoto(format: .jpeg) {
            finish(id, .failure(Failure("Las gafas no aceptaron la petición de foto.")))
        }
    }

    private func receive(_ data: Data, id: UUID) {
        guard operation == id, shutterSent else { return }
        guard UIApplication.shared.applicationState == .active,
              sdk?.registrationState == .registered else { cancel(); return }
        guard data.count <= 10 * 1024 * 1024,
              data.starts(with: [0xff, 0xd8, 0xff]), UIImage(data: data) != nil else {
            finish(id, .failure(Failure("JPEG no válido o mayor de 10 MB.")))
            return
        }
        finish(id, .success(data))
    }

    private func begin(timeout seconds: Int) -> UUID {
        let id = UUID()
        operation = id
        busy = true
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) }
            catch { return }
            guard let self, self.operation == id else { return }
            if self.reply != nil {
                self.finish(id, .failure(Failure("Se agotó el tiempo de captura.")))
            } else {
                self.failAuthorization(id, "La autorización sigue pendiente. Revisa Meta AI.")
            }
        }
        return id
    }

    private func failAuthorization(_ id: UUID, _ message: String) {
        guard operation == id, reply == nil else { return }
        clearOperation()
        status = message
    }

    private func clearOperation() {
        operation = nil
        pending?.cancel()
        pending = nil
        deadline?.cancel()
        deadline = nil
        busy = false
    }

    private func finish(_ id: UUID, _ result: Result<Data, Error>) {
        guard operation == id, let callback = reply else { return }
        // Invalidate before stopping. Late events, including callbacks caused
        // by stop(), must never complete this request or a subsequent request.
        reply = nil
        clearOperation()
        shutterSent = false
        listeners?.clear()
        listeners = nil
        camera?.stop()
        camera = nil
        let previous = session
        session = nil
        if let previous, previous.state != .stopped {
            busy = true
            previous.stop()
            // DAT tears down asynchronously. Hold off a subsequent session for
            // up to three seconds, including when a device disconnected.
            drain = Task { @MainActor [weak self] in
                for _ in 0..<30 where previous.state != .stopped {
                    do { try await Task.sleep(for: .milliseconds(100)) }
                    catch { return }
                }
                self?.busy = false
                self?.drain = nil
            }
        }
        switch result {
        case .success: status = "Foto recibida. Cámara detenida."
        case .failure(let issue): status = issue is CancellationError ? "Captura cancelada." : issue.localizedDescription
        }
        callback(result)
    }
}
