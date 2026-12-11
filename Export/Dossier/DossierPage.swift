import SwiftUI

/// One US Letter page of the PDF dossier, with a header, page number, and white background.
struct DossierPage<Content: View>: View {
    static var size: CGSize { CGSize(width: 612, height: 792) }

    let username: String
    let title: String
    let number: Int
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("u/\(username)")
                    .bold()
                    .foregroundStyle(Theme.redditTint)
                Spacer()
                Text(title)
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            Divider()
            content
            Spacer(minLength: 0)
            HStack {
                Text("Reddownloader dossier · \(Date.now.formatted(date: .abbreviated, time: .shortened))")
                Spacer()
                Text("Page \(number)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(36)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}
