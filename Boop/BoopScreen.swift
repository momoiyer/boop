import SwiftUI

enum BoopPalette {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.14, green: 0.12, blue: 0.11)
            : Color(red: 0.98, green: 0.95, blue: 0.90)
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.22, green: 0.18, blue: 0.16)
            : Color(red: 1, green: 0.985, blue: 0.96)
    }
}

struct BoopScreen<Content: View, Actions: View>: View {
    let title: String
    var back: (() -> Void)? = nil
    let toggleAppearance: () -> Void
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                if let back {
                    Button("Back", systemImage: "chevron.left", action: back)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                Text("BOOP")
                    .font(.system(.headline, design: .rounded, weight: .black))
                    .tracking(2)
                    .foregroundStyle(.tint)
                Spacer()
                Button(
                    scheme == .dark ? "Switch to Light mode" : "Switch to Dark mode",
                    systemImage: scheme == .dark ? "sun.max" : "moon",
                    action: toggleAppearance
                )
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .background(BoopPalette.surface(scheme), in: Circle())
                .accessibilityIdentifier("appearanceToggle")
            }
            .padding(.horizontal, 24)

            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("pageTitle")
                Spacer(minLength: 8)
                actions()
            }
            .padding(.horizontal, 24)

            content()
                .scrollContentBackground(.hidden)
        }
        .background(BoopPalette.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension BoopScreen where Actions == EmptyView {
    init(title: String, toggleAppearance: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, toggleAppearance: toggleAppearance, actions: { EmptyView() }, content: content)
    }
}

struct BoopEditorActions: View {
    var cancel: () -> Void
    var canSave: Bool
    var save: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("Cancel", systemImage: "xmark", action: cancel)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Button("Save", systemImage: "checkmark", action: save)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(!canSave)
        }
    }
}
