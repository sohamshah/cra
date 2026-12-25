import BlasKit
import CraCore
import SwiftUI

// This fork's look in the Settings window and its sheets: chalk and paper, thin rules, square edges, its lettering on what is
// pressed. Every part here is as it was in a copy without the look, so Settings' own files only name the part.

extension View {
    /// Settings' window and each sheet over it: plain ink for what has no colour of its own.
    @ViewBuilder func settingsLook() -> some View {
        if ForkIdentity.wearsItsLook {
            foregroundStyle(.blas(.ink), .blas(.muted), .blas(.controlLine))
                .buttonStyle(SettingsCutButton()).textFieldStyle(BlasField())
        } else {
            self
        }
    }

    /// A sheet's own ground under the look.
    @ViewBuilder func settingsSheet() -> some View {
        if ForkIdentity.wearsItsLook { settingsLook().background(.blas(.canvas)) } else { self }
    }

    /// A line to type in, on a card.
    @ViewBuilder func settingsField() -> some View {
        if ForkIdentity.wearsItsLook { textFieldStyle(BlasField()) } else { textFieldStyle(.roundedBorder) }
    }

    /// Words to press, in the colour of links.
    @ViewBuilder func settingsLinkButton() -> some View {
        if ForkIdentity.wearsItsLook { buttonStyle(.plain).foregroundStyle(.blas(.accent)).editorPointer(.link) } else { buttonStyle(.link) }
    }

    /// The one thing to press in a sheet or a row: Return's button, which the Mac fills with its accent.
    @ViewBuilder func settingsMainButton(prominent: Bool = false) -> some View {
        if ForkIdentity.wearsItsLook { buttonStyle(SettingsCutButton(isMain: true)) } else if prominent { buttonStyle(.borderedProminent) } else { self }
    }
}

extension Color {
    static let settingsMuted = Color.look(.muted, .secondary)
    /// What went wrong. Clay is the fork's one colour, and the words say that it is a problem.
    static let settingsProblem = Color.look(.accent, .red)
}
extension ShapeStyle where Self == AnyShapeStyle {
    /// `.secondary`. A text's own `.secondary` is half of its first colour, too faint on chalk and never the fork's muted ink.
    static var settingsMuted: AnyShapeStyle { ForkIdentity.wearsItsLook ? AnyShapeStyle(Color.blas(.muted)) : AnyShapeStyle(.secondary) }
}

/// `BlasButton` at the sizes of Settings' rows.
struct SettingsCutButton: ButtonStyle {
    var isMain = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let small = size == .small || size == .mini
        configuration.label
            .font(BlasType.slip(small ? BlasLook.Size.label : BlasLook.Size.button))
            .lineLimit(1)
            .foregroundStyle(isMain ? .blas(.onFocal) : configuration.role == .destructive ? .blas(.accent) : .blas(.ink))
            .offset(y: configuration.isPressed ? 1 : 0)
            .padding(.horizontal, small ? 8 : 10).frame(minHeight: small ? 20 : SettingsMetrics.controlHeight)
            .background(isMain ? .blas(.focalFill) : hovered || configuration.isPressed ? Color.blas(.hover) : .clear)
            .overlay { if !isMain { Rectangle().strokeBorder(.blas(.controlLine), lineWidth: 1) } }
            .opacity(!enabled ? 0.45 : isMain && hovered && !configuration.isPressed ? 0.88 : 1)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

/// One of two or three, side by side: the Mac's segments, or the fork's squares with a shared edge.
struct SettingsSegments<Value: Hashable>: View {
    let name: String
    let options: [(value: Value, title: String)]
    @Binding var picked: Value

    var body: some View {
        if ForkIdentity.wearsItsLook {
            BlasChoice(name: name, options: options, picked: $picked)
        } else {
            Picker(name, selection: $picked) { ForEach(options, id: \.value) { Text(verbatim: $0.title).tag($0.value) } }
                .pickerStyle(.segmented).labelsHidden()
        }
    }
}

/// A page's name in the list down the left, as a place in Memory's rail: between rules, the one shown on the page's own ground
/// with clay at its edge.
struct SettingsRailRow: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(BlasType.slip(BlasLook.Size.place)).foregroundStyle(.blas(.ink))
                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(BlasRowButton(selected: selected))
        .overlay(alignment: .leading) { if selected { Rectangle().fill(.blas(.accent)).frame(width: 2, height: 20) } }
        .overlay(alignment: .bottom) { BlasRule() }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The chosen tab: an index card's tab, cut from the page under it, with clay along its top.
struct SettingsCutTab: ViewModifier {
    let selected: Bool
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .frame(height: SettingsMetrics.tabBarHeight)
            .background(alignment: .top) {
                if selected {
                    // Over the line under the bar.
                    Rectangle().fill(.blas(.canvas)).frame(height: SettingsMetrics.tabBarHeight + 1)
                        .overlay(alignment: .top) { Rectangle().fill(.blas(.accent)).frame(height: 2) }
                        .overlay { HStack { BlasRule(vertical: true); Spacer(minLength: 0); BlasRule(vertical: true) }.padding(.bottom, 1) }
                } else if hovered {
                    Rectangle().fill(.blas(.hover)).frame(height: SettingsMetrics.tabBarHeight)
                }
            }
            .zIndex(selected ? 1 : 0)
            .onHover { hovered = $0 }
            .onAppear { if selected { SettingsTabLookSetting.shared.drawn = "outlined" } }
    }
}

/// A line over a pane with the one thing to do about it: Arc's pill with its blue button, or a strip with a clay one.
struct SettingsCallout: View {
    let text: Text
    let title: String
    let symbol: String
    /// Between the words and the button in Cra's.
    var gap: CGFloat = 12
    let action: () -> Void

    var body: some View {
        if ForkIdentity.wearsItsLook {
            HStack(spacing: 14) {
                text.font(.system(size: BlasLook.Size.body)).foregroundStyle(.blas(.ink))
                Button(title, action: action).buttonStyle(SettingsCutButton(isMain: true))
            }
            .padding(.leading, 14).padding(.trailing, 6).frame(height: 36)
            .background(.blas(.surface)).overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1) }
        } else {
            HStack(spacing: gap) {
                text.font(.system(size: Design.TypeSize.body))
                Button(action: action) {
                    Label(title, systemImage: symbol)
                        .font(.system(size: Design.TypeSize.body, weight: .medium)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: SettingsMetrics.calloutCorner, style: .continuous).fill(Color.settingsAccent))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
