import SwiftUI
import OptiKit
import OptiInterface

/// First launch: which half of the app the user needs. Either half can be
/// added later in Réglages, so this is a starting point, not a commitment.
struct ModeChooser: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var choice: AppMode = .both

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bienvenue dans OptiHoraire")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Que voulez-vous en faire ? Vous pourrez changer ce choix dans Réglages.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 12) {
                    ForEach(AppMode.allCases, id: \.self) { mode in
                        ModeCard(mode: mode, isSelected: choice == mode) {
                            choice = mode
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Utilisation")
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier(ScreenshotID.modeChooser)
        .safeAreaInset(edge: .bottom) {
            Button {
                store.mode = choice
            } label: {
                Text("Continuer")
                    .font(.headline)
                    .frame(maxWidth: 512)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier(ScreenshotID.modeContinue)
            .accessibilityHint("Ouvre OptiHoraire en mode « \(choice.title) ».")
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            #if !os(visionOS)
            // The window's glass already sits behind the button on Vision Pro.
            .background {
                if reduceTransparency {
                    Rectangle().fill(.background).ignoresSafeArea()
                } else {
                    Rectangle().fill(.bar).ignoresSafeArea()
                }
            }
            #endif
        }
        .haptic(.selection, trigger: choice)
    }
}

private struct ModeCard: View {
    let mode: AppMode
    let isSelected: Bool
    let select: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(Entitlements.self) private var entitlements
    @ScaledMetric(relativeTo: .title2) private var iconSize: CGFloat = 48

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        Button(action: select) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Stacked at the accessibility sizes so the summary keeps
                    // the full width.
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            icon
                            Spacer(minLength: 0)
                            checkmark
                        }
                        text
                    }
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        icon
                        text
                        Spacer(minLength: 0)
                        checkmark
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.background.secondary, in: shape)
            .overlay {
                // Selection is shown by the outline, the filled icon and the
                // checkmark, so it never rests on colour alone.
                if isSelected {
                    shape.strokeBorder(.tint, lineWidth: contrast == .increased ? 3 : 2)
                } else if contrast == .increased {
                    shape.strokeBorder(.secondary, lineWidth: 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(PressableCardStyle())
        #if os(iOS) || os(visionOS)
        .hoverEffect(.highlight)
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityInputLabels([Text(mode.title)])
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mode.title)
                .font(.headline)
            Text(mode.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // Ce qui est gratuit et ce qu’ajoute OptiHoraire Plus, en mots :
            // le choix reste libre, rien n’est bloqué ici.
            if !entitlements.isSubscribed {
                Label(mode.plusNote, systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
    }

    private var icon: some View {
        Image(systemName: mode.systemImage)
            .font(.title2)
            .foregroundStyle(isSelected ? AnyShapeStyle(.background) : AnyShapeStyle(.tint))
            .frame(width: iconSize, height: iconSize)
            .background(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.12)),
                in: .rect(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }

    private var checkmark: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .accessibilityHidden(true)
    }
}

/// Answers on touch-down with a slight press, like a system cell. No
/// scaling with Reduce Motion: a dim says the same thing.
private struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(.spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
    }
}
