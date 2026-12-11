import Foundation

/// Turns album and clip links into the files they contain, using each host's public API.
actor MediaResolver {
    static let shared = MediaResolver()

    /// Redgifs hands out anonymous tokens that last about a day.
    private var redgifsToken: (value: String, expires: Date)?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    /// The HD MP4 of a Redgifs clip.
    func redgifsVideoURL(id: String) async throws -> URL {
        let json: [String: Any]
        do {
            json = try await fetchJSON(redgifsRequest(id: id, token: redgifsAccessToken()))
        } catch DownloadError.badStatus(401) {
            // The token expired early; get a fresh one and try once more.
            redgifsToken = nil
            json = try await fetchJSON(redgifsRequest(id: id, token: redgifsAccessToken()))
        }

        let urls = (json["gif"] as? [String: Any])?["urls"] as? [String: Any]
        guard let string = urls?["hd"] as? String ?? urls?["sd"] as? String, let url = URL(string: string) else {
            throw DownloadError.mediaNotFound
        }
        return url
    }

    /// The images and videos in an Imgur album. Imgur's API needs a Client ID, which anyone can
    /// register for free at api.imgur.com.
    func imgurAlbumURLs(id: String, clientID: String) async throws -> [URL] {
        var request = URLRequest(url: URL(string: "https://api.imgur.com/3/album/\(id)/images")!)
        request.setValue("Client-ID \(clientID)", forHTTPHeaderField: "Authorization")

        let json = try await fetchJSON(request)
        let images = json["data"] as? [[String: Any]] ?? []
        return images.compactMap { image in
            // Animated items have an `mp4` link alongside the `link` to the GIF.
            (image["mp4"] as? String ?? image["link"] as? String).flatMap { URL(string: $0) }
        }
    }

    private func redgifsRequest(id: String, token: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.redgifs.com/v2/gifs/\(id)")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("https://www.redgifs.com/", forHTTPHeaderField: "Referer")
        return request
    }

    private func redgifsAccessToken() async throws -> String {
        if let redgifsToken, redgifsToken.expires > .now {
            return redgifsToken.value
        }
        let json = try await fetchJSON(URLRequest(url: URL(string: "https://api.redgifs.com/v2/auth/temporary")!))
        guard let token = json["token"] as? String else { throw DownloadError.mediaNotFound }
        redgifsToken = (token, .now.addingTimeInterval(12 * 60 * 60))
        return token
    }

    private func fetchJSON(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw DownloadError.badStatus(http.statusCode)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DownloadError.mediaNotFound
        }
        return json
    }
}
