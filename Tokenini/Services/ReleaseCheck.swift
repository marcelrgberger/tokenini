import Foundation

// Local builds without a Sparkle verification key can report releases but cannot install them.
enum ReleaseCheck: Equatable {
    case notFound, current, available(String), failed

    static func latest(installed: String) async -> ReleaseCheck {
        let url = URL(string: "https://api.github.com/repos/marcelrgberger/tokenini/releases/latest")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 12))
            guard let http = response as? HTTPURLResponse else { return .failed }
            return try result(status: http.statusCode, data: data, installed: installed)
        } catch { return .failed }
    }

    static func result(status: Int, data: Data, installed: String) throws -> ReleaseCheck {
        if status == 404 { return .notFound }
        guard status == 200 else { throw URLError(.badServerResponse) }
        struct Release: Decodable { let tagName: String }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let tag = try decoder.decode(Release.self, from: data).tagName
        guard let match = tag.wholeMatch(of: /v([0-9]+\.[0-9]+\.[0-9]+)/),
              installed.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil else {
            throw URLError(.cannotParseResponse)
        }
        let version = String(match.1)
        return version.compare(installed, options: .numeric) == .orderedDescending ? .available(version) : .current
    }
}
