import SwiftUI
import OptiKit
import OptiInterface

/// First launch: which half of the app the user needs. Either half can be
/// added later in Réglages, so this is a starting point, not a commitment.
struct ModeChooser: View {
    @Environment(Store.self) private var store
    @State private var choice: AppMode = .both

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bienvenue dans OptiHoraire")
                        .font(.largeTitle.bold())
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
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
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
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .sensoryFeedback(.selection, trigger: choice)
    }
}

private struct ModeCard: View {
    let mode: AppMode
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: mode.systemImage)
                    .font(.title2)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                    .frame(width: 48, height: 48)
                    .background(
                        isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.12)),
                        in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.title)
                        .font(.headline)
                    Text(mode.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .background(.background.secondary, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            }
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
