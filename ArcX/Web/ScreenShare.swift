import AppKit
import CoreImage
import ScreenCaptureKit
import WebKit

/// Screen sharing for `getDisplayMedia`. WebKit has no public hook for it in a third-party web
/// view, so the page shim calls here instead. The user picks a window or display in macOS's own
/// sharing picker (every time; ArcX never remembers "Allow"), ScreenCaptureKit captures it, and
/// downscaled JPEG frames are pushed into a canvas in the page whose `captureStream()` is the
/// MediaStream the site receives. Limits: video only (no audio), ~10 frames per second, capped at
/// 1280 px wide — a deliberate trade for staying on public API.
@MainActor
final class ScreenShareCoordinator: NSObject, SCContentSharingPickerObserver {
    private var sessions: [ObjectIdentifier: ScreenShareSession] = [:]
    private var pickerContinuation: CheckedContinuation<SCContentFilter?, Never>?

    func start(for webView: WKWebView, host: String) async -> [String: Any] {
        let id = ObjectIdentifier(webView)
        stop(for: webView)
        guard let filter = await pick() else { return ["state": "denied"] }
        let size = Self.captureSize(for: filter)
        let session = ScreenShareSession(webView: webView) { [weak self] in
            self?.sessions[id] = nil
        }
        do {
            try await session.start(filter: filter, size: size)
        } catch {
            return ["state": "denied"]
        }
        sessions[id] = session
        return ["state": "granted", "width": Int(size.width), "height": Int(size.height)]
    }

    func stop(for webView: WKWebView) {
        let id = ObjectIdentifier(webView)
        sessions[id]?.stop(notifyPage: true)
        sessions[id] = nil
    }

    private static func captureSize(for filter: SCContentFilter) -> CGSize {
        let scale = CGFloat(filter.pointPixelScale)
        var width = max(filter.contentRect.width * scale, 2)
        var height = max(filter.contentRect.height * scale, 2)
        if width > 1280 {
            height *= 1280 / width
            width = 1280
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    // MARK: Picker

    private func pick() async -> SCContentFilter? {
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = [.singleWindow, .singleDisplay]
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        defer {
            picker.isActive = false
            picker.remove(self)
        }
        return await withCheckedContinuation { continuation in
            pickerContinuation = continuation
            picker.present()
        }
    }

    private func finishPicking(_ filter: SCContentFilter?) {
        pickerContinuation?.resume(returning: filter)
        pickerContinuation = nil
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in self.finishPicking(filter) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in self.finishPicking(nil) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in self.finishPicking(nil) }
    }
}

/// One running capture, tied to one web view.
@MainActor
final class ScreenShareSession: NSObject, SCStreamOutput, SCStreamDelegate {
    private weak var webView: WKWebView?
    private var stream: SCStream?
    private let onEnd: () -> Void
    private var frameInFlight = false
    private var ended = false
    private nonisolated let context = CIContext()
    private let queue = DispatchQueue(label: "arcx.screenshare", qos: .userInitiated)

    init(webView: WKWebView, onEnd: @escaping () -> Void) {
        self.webView = webView
        self.onEnd = onEnd
    }

    func start(filter: SCContentFilter, size: CGSize) async throws {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = true
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop(notifyPage: Bool) {
        guard !ended else { return }
        ended = true
        let stream = stream
        self.stream = nil
        Task { try? await stream?.stopCapture() }
        if notifyPage {
            webView?.evaluateJavaScript("window.__arcxScreenEnded && window.__arcxScreenEnded()",
                                        in: nil, in: .page, completionHandler: nil)
        }
        onEnd()
    }

    // The system "Stop sharing" control, or the shared window going away, ends the stream.
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in self.stop(notifyPage: true) }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let pixels = sampleBuffer.imageBuffer else { return }
        // Skip idle/blank frames: only "complete" frames carry new pixels.
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let options = [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6]
        guard let jpeg = context.jpegRepresentation(of: image, colorSpace: colorSpace, options: options) else { return }
        let base64 = jpeg.base64EncodedString()
        Task { @MainActor in self.push(base64) }
    }

    private func push(_ base64: String) {
        // One frame in flight at a time: a slow page drops frames instead of queueing them.
        guard !ended, !frameInFlight, let webView else { return }
        frameInFlight = true
        webView.evaluateJavaScript("window.__arcxScreenFrame && window.__arcxScreenFrame('\(base64)')",
                                   in: nil, in: .page) { [weak self] _ in
            Task { @MainActor in self?.frameInFlight = false }
        }
    }
}
