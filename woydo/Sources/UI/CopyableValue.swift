import SwiftUI
import UIKit

/// A technical value that copies when its displayed value is tapped.
struct CopyableValue: View {
    @AppStorage("app.language") private var language = "ru"
    @State private var copied = false

    let label: String?
    let value: String
    var copyAccessibilityLabel = "client.copy"
    var copiedAccessibilityLabel = "client.copied"
    var font: Font = Typo.monoMd
    var copiedFeedback = true

    private var locale: Locale {
        Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label {
                Text(LocalizedStringKey(label))
                    .font(Typo.labelMd)
                    .foregroundStyle(Theme.onSurfaceVariant)
            }
            Button(action: copyValue) {
                HStack(spacing: 8) {
                    Text(value)
                        .font(font)
                        .foregroundStyle(copied ? Theme.onSecondaryContainer : Theme.onSurface)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if copiedFeedback && copied {
                        Text(L10n.string("client.copied", locale: locale))
                            .font(Typo.labelMd)
                            .foregroundStyle(Theme.onSecondaryContainer)
                            .transition(.opacity)
                    }
                }
                .frame(minHeight: 44, alignment: .leading)
                .padding(.horizontal, 4)
                .background(copiedFeedback && copied ? Theme.secondaryContainer : .clear,
                            in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey(copied ? copiedAccessibilityLabel : copyAccessibilityLabel)))
            .accessibilityValue(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copyValue() {
        UIPasteboard.general.string = value
        guard copiedFeedback else { return }
        withAnimation(.easeOut(duration: 0.18)) { copied = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.easeIn(duration: 0.18)) { copied = false }
        }
    }
}
