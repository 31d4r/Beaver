#if os(iOS)
import SwiftUI

/// The first screen: the beaver icon and a line that points at the Add button. On iPad the
/// whole area also takes files dragged in from another app.
struct MobileEmptyStateView: View {
    let isTargeted: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = Constants.iconSize

    var body: some View {
        ScrollView {
            VStack(spacing: DesignSystem.Spacing.large) {
                Image(.beaverIcon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                    .scaleEffect(isTargeted && !reduceMotion ? Constants.targetedScale : 1)
                    .accessibilityHidden(true)

                Group {
                    if isTargeted {
                        Text(DesignSystem.EmptyState.dropToAdd)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text(DesignSystem.Mobile.emptyMessage)
                            .font(.body)
                            .foregroundStyle(DesignSystem.Colors.supporting)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: Constants.messageWidth)
            }
            .padding(DesignSystem.Spacing.large)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { length, _ in length }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            if isTargeted {
                RoundedRectangle(cornerRadius: Constants.cornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .background(Color.accentColor.opacity(Constants.targetedFill))
                    .padding(DesignSystem.Spacing.medium)
                    .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: Constants.animationDuration), value: isTargeted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(UITestID.emptyState)
    }
}

private enum Constants {
    static let iconSize: CGFloat = 96
    static let targetedScale: CGFloat = 1.08
    static let messageWidth: CGFloat = 440
    static let cornerRadius: CGFloat = 24
    static let targetedFill: Double = 0.08
    static let animationDuration: Double = 0.2
}
#endif
