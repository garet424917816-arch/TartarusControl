import SwiftUI

struct LightingCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Metrics.lightingCardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.blockRadius)
                    .fill(Theme.lightingCardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.blockRadius)
                            .strokeBorder(Theme.lightingCardOutline,
                                          lineWidth: Metrics.lightingCardOutlineWidth)
                    )
            )
    }
}

extension View {
    func lightingCard() -> some View {
        modifier(LightingCard())
    }

    func lightingCardTitle() -> some View {
        font(.system(size: Metrics.lightingCardTitleFontSize, weight: .semibold))
            .foregroundStyle(Theme.secondaryText)
    }

    func lightingFieldCaption() -> some View {
        font(.system(size: Metrics.lightingFieldCaptionFontSize, weight: .medium))
            .foregroundStyle(Theme.secondaryText)
    }

    func lightingNote() -> some View {
        font(.system(size: Metrics.lightingNoteFontSize))
            .foregroundStyle(Theme.secondaryText)
    }
}
