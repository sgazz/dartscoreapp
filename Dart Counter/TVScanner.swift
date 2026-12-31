import SwiftUI
#if os(iOS)
import VisionKit
#elseif os(macOS)
@preconcurrency import AVFoundation
import Vision
#endif

struct TVScanner: View {
    let accept: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var consumed = false
    @State private var unavailable = false

    private func receive(_ raw: String) {
        guard !consumed else { return }
        consumed = true
        accept(raw)
    }

    var body: some View {
        VStack {
            HStack {
                Text("Skeniraj TV kod").font(.headline)
                Spacer()
                Button("Otkaži") { dismiss() }
            }.padding()
            if unavailable {
                Text("Kamera nije dostupna. Proveri dozvolu ili upiši TV kod.").padding()
            } else {
                #if os(iOS)
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    CameraQR(automatic: true, accept: receive)
                } else {
                    Text("Kamera nije dostupna. Upiši TV kod.").padding()
                }
                #elseif os(macOS)
                MacTVPreview(receive: receive, failure: { unavailable = true })
                #endif
            }
        }
        #if os(macOS)
        .frame(width: 540, height: 430)
        #endif
    }
}

#if os(macOS)
private struct MacTVPreview: NSViewRepresentable {
    let receive: @MainActor @Sendable (String) -> Void
    let failure: @MainActor @Sendable () -> Void
    func makeCoordinator() -> Capture {
        Capture(receive: { @MainActor @Sendable [receive] code in receive(code) },
                failure: { @MainActor @Sendable [failure] in failure() })
    }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let preview = AVCaptureVideoPreviewLayer(session: context.coordinator.session)
        preview.videoGravity = .resizeAspect
        view.wantsLayer = true
        view.layer = preview
        context.coordinator.start()
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: Capture) { coordinator.stop() }

    nonisolated final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "DartCounter.TV.capture")
        private let receive: @MainActor @Sendable (String) -> Void
        private let failure: @MainActor @Sendable () -> Void
        private var stopped = false
        private var found = false
        private var last = Date.distantPast

        init(receive: @escaping @MainActor @Sendable (String) -> Void, failure: @escaping @MainActor @Sendable () -> Void) {
            self.receive = receive
            self.failure = failure
        }
        func start() {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
                guard let self else { return }
                self.queue.async {
                    guard !self.stopped else { return }
                    let output = AVCaptureVideoDataOutput()
                    guard allowed, let camera = AVCaptureDevice.default(for: .video),
                          let input = try? AVCaptureDeviceInput(device: camera),
                          self.session.canAddInput(input), self.session.canAddOutput(output) else {
                        Task { @MainActor in self.failure() }
                        return
                    }
                    self.session.addInput(input)
                    output.alwaysDiscardsLateVideoFrames = true
                    output.setSampleBufferDelegate(self, queue: self.queue)
                    self.session.addOutput(output)
                    self.session.startRunning()
                }
            }
        }
        func stop() {
            queue.async {
                self.stopped = true
                self.session.stopRunning()
            }
        }
        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            guard !stopped, !found, Date().timeIntervalSince(last) > 0.2 else { return }
            last = Date()
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try? VNImageRequestHandler(cmSampleBuffer: sampleBuffer, options: [:]).perform([request])
            guard let raw = request.results?.first?.payloadStringValue else { return }
            found = true
            Task { @MainActor in self.receive(raw) }
        }
    }
}
#endif
