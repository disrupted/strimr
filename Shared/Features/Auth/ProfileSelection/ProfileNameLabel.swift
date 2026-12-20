import SwiftUI

struct ProfileNameLabel: View {
    let choice: ProfileChoice
    var isHighlighted = false

    var body: some View {
        Text(choice.name)
            .font(.rowTitle)
            .foregroundStyle(isHighlighted ? .textPrimary : .textSecondary)
            .lineLimit(1)
            .frame(maxWidth: ProfilePickerMetrics.avatarSize * 1.2)
    }
}
