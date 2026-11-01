import Foundation

/// Looks after the local Llama model so nobody runs commands by hand: checks that Ollama is up and
/// has the model, downloads it when it is missing (with progress), and unloads it when it is not
/// needed. ArcX can't start the Ollama program itself (the sandbox forbids launching it), so if it is
/// not running the status says how to start it once for good.
@MainActor
final class OllamaManager: ObservableObject {
    enum Status: Equatable {
        case unknown
        case checking
        case notRunning
        case missingModel
        case pulling(fraction: Double?, text: String)
        case ready
        case failed(String)
    }

    @Published private(set) var status: Status = .unknown

    nonisolated static let base = URL(string: "http://localhost:11434")!

    var fetch: (URLRequest) async throws -> Data = { request in
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
        return data
    }

    /// The lines of a streamed response, as they arrive (the model download reports progress this way).
    var lines: (URLRequest) -> AsyncThrowingStream<String, Error> = { request in
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession(configuration: .ephemeral).bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
                    for try await line in bytes.lines { continuation.yield(line) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private var pulling: Task<Void, Never>?

    /// One line for Settings and the gate page.
    var statusLine: String {
        switch status {
        case .unknown: return "Not checked yet."
        case .checking: return "Checking Ollama…"
        case .notRunning: return "Ollama isn't running. Start it once with `brew services start ollama` and it will start at every login."
        case .missingModel: return "The model isn't downloaded yet."
        case .pulling(let fraction, let text): return fraction.map { "Downloading the model: \(Int($0 * 100))%" } ?? "Downloading the model: \(text)"
        case .ready: return "Llama is ready. It loads when needed and unloads after 90 seconds idle."
        case .failed(let message): return "Couldn't set up the model: \(message)"
        }
    }

    // MARK: Pure helpers

    /// True when `model` is in the `/api/tags` answer. A name without a tag means ":latest".
    nonisolated static func hasModel(_ model: String, in tags: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: tags) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return false }
        let wanted = model.contains(":") ? model : model + ":latest"
        return models.contains { ($0["name"] as? String) == wanted || ($0["model"] as? String) == wanted }
    }

    /// Progress from one line of the download stream.
    nonisolated static func progress(fromLine line: String) -> (fraction: Double?, text: String)? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
        if let error = json["error"] as? String { return (nil, error) }
        let text = json["status"] as? String ?? ""
        if let total = (json["total"] as? NSNumber)?.doubleValue, total > 0, let done = (json["completed"] as? NSNumber)?.doubleValue {
            return (min(1, done / total), text)
        }
        return (nil, text)
    }

    nonisolated static func jsonRequest(_ path: String, _ body: [String: Any]?, timeout: TimeInterval = 10) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.timeoutInterval = timeout
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    // MARK: Checking and downloading

    /// Asks Ollama what it has. Cheap (one small local request); never downloads anything.
    func refresh(model: String) async {
        if case .pulling = status { return }
        status = .checking
        do {
            let tags = try await fetch(Self.jsonRequest("api/tags", nil, timeout: 3))
            status = Self.hasModel(model, in: tags) ? .ready : .missingModel
        } catch {
            status = .notRunning
        }
    }

    /// Checks, and starts the download in the background if the model is missing. Returns at once;
    /// watch `status`. A download already running is left alone.
    func prepare(model: String) async {
        await refresh(model: model)
        if status == .missingModel { startPull(model: model) }
    }

    func startPull(model: String) {
        guard pulling == nil else { return }
        status = .pulling(fraction: nil, text: "starting")
        let request = Self.jsonRequest("api/pull", ["name": model, "stream": true], timeout: 3600)
        let stream = lines(request)
        pulling = Task { [weak self] in
            do {
                for try await line in stream {
                    guard let self, let update = Self.progress(fromLine: line) else { continue }
                    if update.text.lowercased().contains("success") { continue }
                    if update.fraction == nil, update.text.range(of: "error", options: .caseInsensitive) != nil, !update.text.contains(" ") == false {
                        throw URLError(.cannotParseResponse, userInfo: [NSLocalizedDescriptionKey: update.text])
                    }
                    self.status = .pulling(fraction: update.fraction, text: update.text)
                }
                guard let self else { return }
                self.pulling = nil
                await self.refresh(model: model)
            } catch {
                guard let self else { return }
                self.pulling = nil
                self.status = (error as? URLError)?.code == .cannotConnectToHost ? .notRunning : .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Sleeping

    /// Unloads the model now, freeing its memory. Best effort, fire and forget: used when the option is
    /// switched off and when ArcX quits. (Ollama also unloads it by itself after the keep-alive.)
    func unload(model: String) {
        let request = Self.jsonRequest("api/generate", ["model": model, "keep_alive": 0], timeout: 2)
        Task { _ = try? await fetch(request) }
    }

    /// The same, but waits a moment so it goes out before the app exits.
    nonisolated static func unloadBlocking(model: String) {
        let request = jsonRequest("api/generate", ["model": model, "keep_alive": 0], timeout: 1)
        let done = DispatchSemaphore(value: 0)
        URLSession(configuration: .ephemeral).dataTask(with: request) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 1)
    }
}
