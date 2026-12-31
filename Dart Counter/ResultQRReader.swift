import SwiftUI
import PhotosUI
import Vision
import CoreImage
#if os(iOS)
import VisionKit
#endif

nonisolated enum ResultQR {
    static func link(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.contains(where: { $0.isWhitespace || $0.isNewline }),
              let parts = URLComponents(string: value),
              ["https","http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.user == nil, parts.password == nil, parts.host?.isEmpty == false,
              parts.url != nil else { return nil }
        return value
    }

    static func decode(_ data: Data) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        if (try? VNImageRequestHandler(data: data).perform([request])) != nil {
            let urls = (request.results ?? []).compactMap { $0.payloadStringValue.flatMap(link) }
            if !urls.isEmpty { return urls }
        }
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode,
                                        context: CIContext(options: [.useSoftwareRenderer: true]),
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return detector.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString.flatMap(link) }
    }
}

struct ResultQRReader: View {
    @Binding var source: String
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var options: [String] = []
    @State private var error = false
    @State private var selecting = false
    @State private var file = false

    var body: some View {
        Menu {
            #if os(iOS)
            if DataScannerViewController.isSupported {
                Button("Skeniraj kamerom", systemImage: "camera") { camera = true }
            }
            #endif
            Button("QR iz datoteke", systemImage: "folder") { file = true }
            Button("QR iz fotografija", systemImage: "photo") { selecting = true }
        } label: { Label("Pročitaj QR kod", systemImage: "qrcode.viewfinder") }
        .photosPicker(isPresented: $selecting, selection: $photo, matching: .images)
        .task(id: photo) {
            guard let photo else { return }
            defer { self.photo = nil }
            do {
                guard let bytes = try await photo.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                try await scan(bytes)
            } catch { self.error = true }
        }
        .fileImporter(isPresented: $file, allowedContentTypes: [.image]) { result in
            Task {
                do {
                    let url = try result.get()
                    let scope = url.startAccessingSecurityScopedResource()
                    defer { if scope { url.stopAccessingSecurityScopedResource() } }
                    try await scan(Data(contentsOf: url, options: .mappedIfSafe))
                } catch { self.error = true }
            }
        }
        .alert("Nije pronađen QR kod sa veb-linkom.", isPresented: $error) {}
        #if os(iOS)
        .appScreen(isPresented: $camera) {
            ScreenStack {
                CameraQR { raw in
                    camera = false
                    if let url = ResultQR.link(raw) { options = [url] }
                    else { error = true }
                }
                .navigationTitle("Dodirni QR kod")
                .toolbar { ToolbarItem(placement: usesFullScreens ? .screenBack : .automatic) { ScreenBack(fallback: "Otkaži") { camera = false } } }
            }
        }
        #endif
        if !options.isEmpty {
            Text("Izaberi link za izvor rezultata").font(.caption)
            ForEach(options, id: \.self) { url in
                Button { source = url; options = [] } label: {
                    Label(url, systemImage: "checkmark.circle").lineLimit(nil)
                }.buttonStyle(.borderless)
            }
            Button("Otkaži") { options = [] }
        }
    }

    private func scan(_ bytes: Data) async throws {
        let links = try await Task.detached { try ResultQR.decode(bytes) }.value
        options = Array(Set(links)).sorted()
        error = options.isEmpty
    }
}

#if os(iOS)
struct CameraQR: UIViewControllerRepresentable {
    var automatic = false
    let accept: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(accept, automatic: automatic) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])])
        scanner.delegate = context.coordinator
        do { try scanner.startScanning() }
        catch { context.coordinator.unavailable(scanner) }
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let accept: (String) -> Void
        let automatic: Bool
        init(_ accept: @escaping (String) -> Void, automatic: Bool) {
            self.accept = accept
            self.automatic = automatic
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard automatic else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let raw = barcode.payloadStringValue {
                    accept(raw)
                    return
                }
            }
        }
        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue { accept(payload) }
        }
        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            unavailable(scanner)
        }
        func unavailable(_ scanner: DataScannerViewController) {
            let label = UILabel()
            label.numberOfLines = 0
            label.textAlignment = .center
            label.backgroundColor = .systemBackground
            label.text = String(localized: "Kamera nije dostupna. Proveri dozvolu ili izaberi fotografiju.")
            label.frame = scanner.view.bounds
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            scanner.view.addSubview(label)
        }
    }
}
#endif
