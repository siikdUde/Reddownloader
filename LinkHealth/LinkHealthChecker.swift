import Foundation
import SwiftUI

/// Whether a link's media is still online.
nonisolated enum LinkHealthStatus: String, CaseIterable, Identifiable, Sendable {
    case online
    case gone
    case restricted
    case rateLimited
    case serverError
    case unreachable

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .online: "Online"
        case .gone: "Gone"
        case .restricted: "Restricted"
        case .rateLimited: "Rate Limited"
        case .serverError: "Server Error"
        case .unreachable: "Unreachable"
        }
    }

    var systemImage: String {
        switch self {
        case .online: "checkmark.circle.fill"
        case .gone: "xmark.octagon.fill"
        case .restricted: "lock.fill"
        case .rateLimited: "tortoise.fill"
        case .serverError: "exclamationmark.icloud.fill"
        case .unreachable: "wifi.exclamationmark"
        }
    }

    var tint: Color {
        switch self {
        case .online: .green
        case .gone: .red
        case .restricted: .orange
        case .rateLimited: .yellow
        case .serverError: .purple
        case .unreachable: .gray
        }
    }
}

/// The result of checking one link.
nonisolated struct LinkHealth: Identifiable, Sendable {
    let linkID: PostLink.ID
    let url: URL
    let status: LinkHealthStatus
    let statusCode: Int?
    let finalURL: URL?
    let contentType: String?
    let bytes: Int64?
    let checked: Date

    var id: PostLink.ID { linkID }

    var host: String {
        let host = url.host(percentEncoded: false) ?? "unknown"
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Asks each link's host whether the media is still there, with lightweight HEAD requests (or a
/// one-byte GET where HEAD isn't allowed). Hosts that swap deleted images for a placeholder, like
/// Imgur's `removed.png`, count as gone.
nonisolated enum LinkHealthChecker {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let concurrency = 6

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: configuration)
    }()

    @concurrent
    static func check(_ links: [PostLink], progress: @escaping @Sendable (LinkHealth, Int, Int) async -> Void) async -> [LinkHealth] {
        var results: [LinkHealth] = []
        await withTaskGroup(of: LinkHealth.self) { group in
            var pending = links.makeIterator()
            func addNext() {
                guard let link = pending.next() else { return }
                group.addTask { await check(link) }
            }
            for _ in 0..<concurrency {
                addNext()
            }
            while let result = await group.next() {
                results.append(result)
                await progress(result, results.count, links.count)
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                addNext()
            }
        }
        return results
    }

    static func check(_ link: PostLink) async -> LinkHealth {
        let url = MediaHost.directURL(for: link.url)
        var response = await request(url, method: "HEAD")
        // Some hosts refuse HEAD; a ranged GET reads the same headers for one byte.
        if let code = response.code, code == 405 || code == 501 || code == 400 {
            response = await request(url, method: "GET")
        }
        return LinkHealth(
            linkID: link.id,
            url: url,
            status: classify(response.code, finalURL: response.finalURL, error: response.error),
            statusCode: response.code,
            finalURL: response.finalURL,
            contentType: response.contentType,
            bytes: response.bytes,
            checked: .now
        )
    }

    private struct Response {
        var code: Int?
        var finalURL: URL?
        var contentType: String?
        var bytes: Int64?
        var error: (any Error)?
    }

    private static func request(_ url: URL, method: String) async -> Response {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if method == "GET" {
            request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        }
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return Response(finalURL: response.url) }
            var bytes = http.expectedContentLength > 0 ? http.expectedContentLength : nil
            // A ranged reply gives the whole size after the slash: "bytes 0-0/123456".
            if let range = http.value(forHTTPHeaderField: "Content-Range"), let total = range.split(separator: "/").last {
                bytes = Int64(total) ?? bytes
            }
            return Response(code: http.statusCode, finalURL: http.url, contentType: http.mimeType, bytes: bytes)
        } catch {
            return Response(error: error)
        }
    }

    static func classify(_ code: Int?, finalURL: URL?, error: (any Error)?) -> LinkHealthStatus {
        if let finalURL, isRemovedPlaceholder(finalURL) {
            return .gone
        }
        guard let code else {
            return .unreachable
        }
        switch code {
        case 200..<400: return .online
        case 404, 410: return .gone
        case 401, 403, 451: return .restricted
        case 429: return .rateLimited
        case 500...: return .serverError
        default: return .unreachable
        }
    }

    /// Hosts that redirect deleted media to a stand-in image instead of returning 404.
    private static func isRemovedPlaceholder(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path().lowercased()
        return (host.hasSuffix("imgur.com") && path.contains("removed"))
            || (host.hasSuffix("redgifs.com") && path.contains("not-found"))
            || path.hasSuffix("/404.png") || path.hasSuffix("/404.jpg")
    }

    static func csv(_ results: [LinkHealth], titles: [PostLink.ID: String], preserved: Set<PostLink.ID>) -> String {
        var lines = ["title,url,host,status,http_code,final_url,content_type,bytes,saved_locally,checked_utc"]
        let dateFormat = Date.ISO8601FormatStyle()
        for result in results {
            let fields = [
                titles[result.linkID] ?? "",
                result.url.absoluteString,
                result.host,
                result.status.rawValue,
                result.statusCode.map(String.init) ?? "",
                result.finalURL?.absoluteString ?? "",
                result.contentType ?? "",
                result.bytes.map(String.init) ?? "",
                preserved.contains(result.linkID) ? "yes" : "no",
                dateFormat.format(result.checked)
            ]
            lines.append(fields.map { field in
                field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) ? "\"" + field.replacing("\"", with: "\"\"") + "\"" : field
            }.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
