import Foundation

/// Public registration details for a domain, from RDAP, the successor to WHOIS.
nonisolated struct DomainRecord: Codable, Hashable, Sendable {
    let domain: String
    let registered: Date?
    let expires: Date?
    let updated: Date?
    let registrar: String?
    let nameservers: [String]
    let status: [String]
    let checked: Date
    let error: String?

    /// Domains younger than this are flagged: new sites are common in spam and disinformation.
    static let youngDays = 365.0

    var ageDays: Int? {
        registered.map { Int(Date.now.timeIntervalSince($0) / 86_400) }
    }

    var isYoung: Bool {
        (ageDays.map(Double.init) ?? .infinity) < Self.youngDays
    }
}

/// A domain the user linked to, with where it came up.
nonisolated struct DomainMention: Identifiable, Sendable {
    enum Source: String, Sendable {
        case post = "Post links"
        case comment = "Comments"
        case image = "Text in images"
    }

    let domain: String
    var urls: [URL]
    var sources: Set<Source>
    var first: Date?
    var last: Date?

    var id: String { domain }
    var count: Int { urls.count }
}

nonisolated enum DomainIntel {
    /// Hosts that only serve Reddit's own media and pages, which say nothing about the user.
    static let platformDomains: Set<String> = [
        "reddit.com", "redd.it", "redditmedia.com", "redditstatic.com", "imgur.com", "redgifs.com", "gfycat.com", "giphy.com"
    ]

    /// Second-level suffixes where the registrable domain has three labels, e.g. `bbc.co.uk`.
    private static let compoundSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au", "co.nz", "co.jp", "co.kr", "com.br", "com.mx",
        "co.in", "co.za", "com.cn", "com.tr", "com.ar", "com.sg", "com.hk", "co.il"
    ]

    /// The part of a host someone actually registers: `news.example.co.uk` → `example.co.uk`.
    static func registrableDomain(_ host: String) -> String {
        var labels = host.lowercased().split(separator: ".").map(String.init)
        if labels.first == "www" { labels.removeFirst() }
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        return compoundSuffixes.contains(lastTwo) ? labels.suffix(3).joined(separator: ".") : lastTwo
    }

    /// Gathers outside domains from the job's links, the user's archived comments, and text read from images.
    static func mentions(links: [PostLink], comments: [ArchivedComment], imageTexts: [String]) -> [DomainMention] {
        var mentions: [String: DomainMention] = [:]
        func add(_ url: URL, _ source: DomainMention.Source, _ date: Date?) {
            guard let host = url.host(), url.scheme?.hasPrefix("http") == true else { return }
            let domain = registrableDomain(host)
            guard domain.contains("."), !platformDomains.contains(domain) else { return }
            var mention = mentions[domain] ?? DomainMention(domain: domain, urls: [], sources: [])
            if !mention.urls.contains(url) { mention.urls.append(url) }
            mention.sources.insert(source)
            if let date {
                mention.first = min(mention.first ?? date, date)
                mention.last = max(mention.last ?? date, date)
            }
            mentions[domain] = mention
        }

        for link in links {
            add(link.url, .post, link.redditPost?.created)
        }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        func urls(in text: String) -> [URL] {
            detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
        }
        for comment in comments {
            for url in urls(in: comment.body) {
                add(url, .comment, comment.created)
            }
        }
        for text in imageTexts {
            for url in urls(in: text) {
                add(url.scheme == nil ? URL(string: "https://\(url.absoluteString)") ?? url : url, .image, nil)
            }
        }
        return mentions.values.sorted { ($0.count, $1.domain) > ($1.count, $0.domain) }
    }

    // MARK: - RDAP

    static func parseRDAP(_ data: Data, domain: String) -> DomainRecord {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return DomainRecord(domain: domain, registered: nil, expires: nil, updated: nil, registrar: nil, nameservers: [], status: [], checked: .now, error: String(localized: "Unreadable reply"))
        }
        let iso = ISO8601DateFormatter()
        var events: [String: Date] = [:]
        for event in json["events"] as? [[String: Any]] ?? [] {
            if let action = event["eventAction"] as? String, let text = event["eventDate"] as? String {
                events[action] = iso.date(from: text) ?? iso.date(from: text.replacing(/\.\d+/, with: ""))
            }
        }
        var registrar: String?
        for entity in json["entities"] as? [[String: Any]] ?? [] where (entity["roles"] as? [String])?.contains("registrar") == true {
            // vCard arrays look like ["vcard", [["fn", {}, "text", "Name"], …]].
            if let card = entity["vcardArray"] as? [Any], card.count > 1, let fields = card[1] as? [[Any]] {
                registrar = fields.first { $0.first as? String == "fn" }.flatMap { $0.last as? String }
            }
        }
        let nameservers = (json["nameservers"] as? [[String: Any]] ?? []).compactMap { ($0["ldhName"] as? String)?.lowercased() }
        return DomainRecord(
            domain: domain,
            registered: events["registration"],
            expires: events["expiration"],
            updated: events["last changed"],
            registrar: registrar,
            nameservers: nameservers,
            status: json["status"] as? [String] ?? [],
            checked: .now,
            error: nil
        )
    }

    static func lookUp(_ domain: String) async -> DomainRecord {
        guard let url = URL(string: "https://rdap.org/domain/\(domain)") else {
            return DomainRecord(domain: domain, registered: nil, expires: nil, updated: nil, registrar: nil, nameservers: [], status: [], checked: .now, error: "Bad domain")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("application/rdap+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                let reason = status == 404 ? String(localized: "No public registration record") : String(localized: "Lookup failed (\(status))")
                return DomainRecord(domain: domain, registered: nil, expires: nil, updated: nil, registrar: nil, nameservers: [], status: [], checked: .now, error: reason)
            }
            return parseRDAP(data, domain: domain)
        } catch {
            return DomainRecord(domain: domain, registered: nil, expires: nil, updated: nil, registrar: nil, nameservers: [], status: [], checked: .now, error: error.localizedDescription)
        }
    }
}
