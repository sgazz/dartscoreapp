#if os(macOS)
import SwiftUI

// The preference is local to this Mac. It must not follow the player onto a phone.
enum MacDisplay {
    static let key = "mac.displaySize"
    static let steps = [0.8, 0.9, 1.0, 1.1, 1.15]
    static let standard = 2

    static func scale(for size: CGSize, step: Int) -> CGFloat {
        let adjustment = steps[steps.indices.contains(step) ? step : standard]
        let automatic = max(1, min(size.width / 1110, size.height / 710))
        let limit = max(1, min(size.width / 900, size.height / 600))
        return min(limit, max(0.85, automatic * adjustment))
    }
}

struct MacDisplayRoot: View {
    @AppStorage(MacDisplay.key) private var step = MacDisplay.standard
    var body: some View {
        GeometryReader { proxy in
            let scale = MacDisplay.scale(for: proxy.size, step: step)
            // Give SwiftUI the actual logical viewport so controls, scroll bounds and hit tests agree.
            ContentView()
                .font(.system(size: 18))
                .formStyle(.grouped)
                .toggleStyle(.switch)
                .controlSize(.large)
                .environment(\.defaultMinListRowHeight, 60)
                .frame(width: proxy.size.width / scale, height: proxy.size.height / scale)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }
}

struct MacDisplayCommands: Commands {
    @AppStorage(MacDisplay.key) private var step = MacDisplay.standard
    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Uvećaj prikaz") { step += 1 }
                .keyboardShortcut("+").disabled(step >= MacDisplay.steps.count - 1)
            Button("Umanji prikaz") { step -= 1 }
                .keyboardShortcut("-").disabled(step <= 0)
            Button("Automatska veličina") { step = MacDisplay.standard }
                .keyboardShortcut("0")
        }
    }
}

struct MacSizePicker: View {
    @AppStorage(MacDisplay.key) private var step = MacDisplay.standard
    var body: some View {
        Picker("Veličina prikaza", selection: $step) {
            ForEach(MacDisplay.steps.indices, id: \.self) { i in
                if i == MacDisplay.standard {
                    Text("Automatska veličina").tag(i)
                } else {
                    Text(MacDisplay.steps[i], format: .percent).tag(i)
                }
            }
        }.pickerStyle(.menu)
    }
}

struct MacActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.scoreHeading).foregroundStyle(.white)
            .padding(.horizontal, 18).frame(minWidth: 128, minHeight: 50)
            .background(DartPalette.darkGreen, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DartPalette.green, lineWidth: 2))
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.5 : (configuration.isPressed ? 0.75 : 1))
    }
}

extension View {
    func macSegments<Item: Hashable>(_ items: [Item], selection: Binding<Item>, title: @escaping (Item) -> String) -> some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.self) { item in
                let chosen = selection.wrappedValue == item
                Button { selection.wrappedValue = item } label: {
                    Text(title(item)).font(.system(size: 17, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.68)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(chosen ? Color.white : Color.primary)
                        .background(chosen ? DartPalette.darkGreen : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}
#endif
