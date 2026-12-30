import SwiftUI
#if os(iOS)
import UIKit
#endif

struct DartboardHit: Equatable {
    let segment: Int
    let multiplier: DartMultiplier
    let normalizedPoint: CGPoint

    var score: Int {
        guard segment != 0 else { return 0 }
        if segment == 25 { return multiplier == .double ? 50 : 25 }
        return segment * multiplier.rawValue
    }

    var label: String {
        if segment == 0 { return "MISS · 0" }
        if segment == 25 { return multiplier == .double ? "BULL · 50" : "25 · 25" }
        let prefix = switch multiplier { case .single: "S"; case .double: "D"; case .triple: "T" }
        return "\(prefix)\(segment) · \(score)"
    }
}

enum DartboardGeometry {
    static let clockwiseSegments = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]

    static func hit(at point: CGPoint, in size: CGFloat) -> DartboardHit {
        let center = CGPoint(x: size / 2, y: size / 2)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let radius = hypot(dx, dy) / size
        let normalized = CGPoint(x: point.x / size, y: point.y / size)

        if radius <= 0.0245 { return DartboardHit(segment: 25, multiplier: .double, normalizedPoint: normalized) }
        if radius <= 0.0485 { return DartboardHit(segment: 25, multiplier: .single, normalizedPoint: normalized) }
        guard radius <= 0.383 else { return DartboardHit(segment: 0, multiplier: .single, normalizedPoint: normalized) }

        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }
        let sectorAngle = 2 * Double.pi / 20
        let index = Int((angle + sectorAngle / 2) / sectorAngle) % 20
        let segment = clockwiseSegments[index]
        let multiplier: DartMultiplier
        if (0.207...0.241).contains(radius) { multiplier = .triple }
        else if (0.350...0.383).contains(radius) { multiplier = .double }
        else { multiplier = .single }
        return DartboardHit(segment: segment, multiplier: multiplier, normalizedPoint: normalized)
    }
}

struct CheckoutTarget: Hashable, Identifiable {
    let segment: Int
    let multiplier: DartMultiplier
    let label: String
    var id: String { label }

    static func route(from hint: String) -> [CheckoutTarget] {
        hint.components(separatedBy: " · ").compactMap { token in
            if token == "Bull" { return CheckoutTarget(segment: 25, multiplier: .double, label: token) }
            if token == "25" { return CheckoutTarget(segment: 25, multiplier: .single, label: token) }
            guard let prefix = token.first, let segment = Int(token.dropFirst()), (1...20).contains(segment) else { return nil }
            let multiplier: DartMultiplier
            switch prefix {
            case "D": multiplier = .double
            case "T": multiplier = .triple
            default: multiplier = .single
            }
            return CheckoutTarget(segment: segment, multiplier: multiplier, label: token)
        }
    }
}

struct CheckoutMask: Shape {
    let targets: [CheckoutTarget]

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()

        for target in Set(targets) {
            if target.segment == 25 {
                if target.multiplier == .single {
                    addWedge(to: &path, center: center, size: size, inner: 0.0245, outer: 0.0485, start: 0, end: 2 * .pi, steps: 64)
                } else {
                    let radius = size * 0.0245
                    path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                }
                continue
            }

            guard let index = DartboardGeometry.clockwiseSegments.firstIndex(of: target.segment) else { continue }
            let centerAngle = Double(index) * (2 * .pi / 20)
            let halfSector = Double.pi / 20
            let ranges: [(Double, Double)]
            switch target.multiplier {
            case .double: ranges = [(0.350, 0.383)]
            case .triple: ranges = [(0.207, 0.241)]
            case .single: ranges = [(0.0485, 0.207), (0.241, 0.350)]
            }
            for range in ranges {
                addWedge(to: &path, center: center, size: size, inner: range.0, outer: range.1, start: centerAngle - halfSector, end: centerAngle + halfSector)
            }
        }
        return path
    }

    private func addWedge(to path: inout Path, center: CGPoint, size: CGFloat, inner: Double, outer: Double, start: Double, end: Double, steps: Int = 12) {
        func point(radius: Double, angle: Double) -> CGPoint {
            CGPoint(
                x: center.x + CGFloat(sin(angle) * radius) * size,
                y: center.y - CGFloat(cos(angle) * radius) * size
            )
        }
        path.move(to: point(radius: outer, angle: start))
        for step in 1...steps {
            let angle = start + (end - start) * Double(step) / Double(steps)
            path.addLine(to: point(radius: outer, angle: angle))
        }
        for step in stride(from: steps, through: 0, by: -1) {
            let angle = start + (end - start) * Double(step) / Double(steps)
            path.addLine(to: point(radius: inner, angle: angle))
        }
        path.closeSubpath()
    }
}

#if os(iOS)
private struct CheckoutSpotlight: View {
    let target: CheckoutTarget?
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var artwork: some View {
        Image("DartBoard")
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
    }

    var body: some View {
        artwork.overlay {
            ZStack {
                artwork
                    .saturation(0.55)
                    .brightness(-0.15)
                    // Keep the printed numbers and the outer surround at full contrast.
                    .mask { Circle().frame(width: size * 0.766, height: size * 0.766) }
                    .opacity(target == nil ? 0 : 1)

                if let target {
                    artwork
                        .brightness(0.12)
                        .mask(CheckoutMask(targets: [target]))
                        .shadow(color: .white.opacity(0.24), radius: 4)
                        .id(target)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
            }
            .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: target)
    }
}
#endif

struct CheckoutDartboardView: View {
    let hint: String
    private var targets: [CheckoutTarget] { CheckoutTarget.route(from: hint) }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                let size = min(proxy.size.width, proxy.size.height)
                ZStack {
                    #if os(iOS)
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        CheckoutSpotlight(target: targets.first, size: size)
                    } else {
                        legacyArtwork(size: size)
                    }
                    #else
                    legacyArtwork(size: size)
                    #endif
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Checkout meta: \(hint)")
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxHeight: 350)

            HStack(spacing: 7) {
                ForEach(Array(targets.enumerated()), id: \.offset) { index, target in
                    HStack(spacing: 5) {
                        Text("\(index + 1)").font(.caption2.bold()).foregroundStyle(.secondary)
                        Text(target.label).font(.headline.monospacedDigit())
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(DartPalette.green.opacity(0.13), in: Capsule())
                }
            }
        }
    }

    private func legacyArtwork(size: CGFloat) -> some View {
        ZStack {
            Image("DartBoard")
                .resizable().interpolation(.high).scaledToFit()
                .saturation(0).brightness(-0.28).opacity(0.58)
                .frame(width: size, height: size)
            Image("DartBoard")
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .mask(CheckoutMask(targets: targets))
            CheckoutMask(targets: targets)
                .stroke(DartPalette.green, lineWidth: max(1.5, size * 0.005))
                .shadow(color: DartPalette.green.opacity(0.8), radius: 4)
        }
    }
}

struct DartboardInputView: View {
    @ObservedObject var store: GameStore
    var fitsPanel = false
    @State private var lastHit: DartboardHit?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                if fitsPanel {
                    Text("Dodirni polje za unos pogotka").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("VIRTUELNA META").font(.caption.bold()).foregroundStyle(.secondary)
                        Text("Dodirni polje za unos pogotka").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(lastHit?.label ?? "—")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(lastHit?.score == 0 ? Color.secondary : DartPalette.green)
            }

            if fitsPanel {
                target.frame(maxHeight: 620)
            } else {
                target.aspectRatio(1, contentMode: .fit)
                    .frame(maxHeight: 620)

                Label("Pogrešan dodir možeš vratiti dugmetom Undo.", systemImage: "arrow.uturn.backward")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var target: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                boardArtwork(size: size)
                    .clipShape(Circle())

                if let lastHit {
                    Circle()
                        .fill(DartPalette.red)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(DartPalette.offWhite, lineWidth: 2))
                        .shadow(color: .black.opacity(0.7), radius: 3)
                        .position(x: lastHit.normalizedPoint.x * size, y: lastHit.normalizedPoint.y * size)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(SpatialTapGesture().onEnded { value in
                let hit = DartboardGeometry.hit(at: value.location, in: size)
                lastHit = hit
                store.selectedMultiplier = hit.multiplier
                store.throwDart(segment: hit.segment)
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Virtuelna pikado meta")
            .accessibilityHint("Za VoiceOver unos koristi režim Strelice")
            .frame(width: fitsPanel ? proxy.size.width : size,
                   height: fitsPanel ? proxy.size.height : size)
        }
    }

    @ViewBuilder
    private func boardArtwork(size: CGFloat) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            let hint = store.winnerIndex == nil ? store.checkoutHint : nil
            CheckoutSpotlight(target: hint.flatMap { CheckoutTarget.route(from: $0).first }, size: size)
        } else {
            originalArtwork(size: size)
        }
        #else
        originalArtwork(size: size)
        #endif
    }

    private func originalArtwork(size: CGFloat) -> some View {
        Image("DartBoard")
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
    }
}
