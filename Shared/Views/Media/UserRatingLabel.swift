import SwiftUI

/// The user's own rating, set beside the public ones.
struct UserRatingLabel: View {
    let rating: UserRating
    var iconHeight: CGFloat = 18

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0 ..< RatingStarsLayout.starCount, id: \.self) { index in
                Image(systemName: RatingStarsLayout.fill(ofStar: index, value: rating.value).systemImage)
            }
        }
        .font(.system(size: iconHeight))
        // A star's visual centre is below the centre of its bounds, so it looks low beside the logos.
        .offset(y: -iconHeight / 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("media.rating.mine"))
        .accessibilityValue(Text(verbatim: UserRating.accessibilityValue(rating.value)))
    }
}
