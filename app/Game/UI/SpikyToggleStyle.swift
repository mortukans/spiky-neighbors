import SwiftUI

/// The game's switch: green capsule when on, paper-edge when off, a white knob with a lip. The whole row is the
/// touch target (44 pt or more). Use it on Pause and Settings:
///
///     Toggle(app.text("settings.sound"), isOn: binding).toggleStyle(SpikyToggleStyle())
struct SpikyToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SpikyToggleBody(configuration: configuration)
    }
}

private struct SpikyToggleBody: View {
    let configuration: ToggleStyleConfiguration

    @Environment(\.theme) private var theme

    var body: some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .font(theme.font(.bodyBold, size: theme.typeSize("body") + 1))
                    .foregroundStyle(theme.paint("ink"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? theme.paint("green") : theme.paint("paperEdge"))
                        .frame(width: 54, height: 32)
                    Circle()
                        .fill(theme.paint("white"))
                        .background(Circle().fill(theme.paint("paperEdge")).offset(y: 2))
                        .frame(width: 26, height: 26)
                        .padding(3)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isOn)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}
