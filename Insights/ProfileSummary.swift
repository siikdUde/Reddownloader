import FoundationModels

/// What the on-device model writes about a profile, filled in field by field as it streams.
@Generable
struct ProfileSummary {
    @Guide(description: "Two or three friendly sentences describing what this person posts about and the communities they're part of.")
    var overview: String

    @Guide(description: "Short themes that run through their posts, two to four words each.", .count(3...5))
    var themes: [String]

    @Guide(description: "One sentence about their posting rhythm: how often, how consistently, and when they were most active.")
    var rhythm: String
}
