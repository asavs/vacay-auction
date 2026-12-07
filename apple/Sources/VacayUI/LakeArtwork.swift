import SwiftUI

struct LakeArtwork: View {
    let baseURL: URL

    var body: some View {
        GeometryReader { bounds in
            AsyncImage(url: baseURL.appending(path: "art/lake.jpg")) { image in
                image.resizable().scaledToFill()
                    .frame(width: bounds.size.width, height: bounds.size.height)
            } placeholder: {
                Color.secondary.opacity(0.08)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}
