import Foundation

/// Plain-language wording for network failures, so screens say "You're offline" instead of
/// "The operation couldn't be completed (NSURLErrorDomain error -1009)". Coverage on the course is patchy,
/// so this shows up a lot.
public enum NetworkProblem: Equatable, Sendable {
    case offline
    case signedOut
    case server
    case other(String)

    public init(_ error: Error) {
        if let api = error as? APIError {
            switch api.status {
            case 401: self = .signedOut
            case 500...: self = .server
            default: self = .other(api.message)
            }
            return
        }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                 .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff, .dnsLookupFailed:
                self = .offline
            default:
                self = .other(url.localizedDescription)
            }
            return
        }
        self = .other(error.localizedDescription)
    }

    /// Short headline for an empty or error state.
    public var title: String {
        switch self {
        case .offline: "You're offline"
        case .signedOut: "Signed out"
        case .server: "Server trouble"
        case .other: "Something went wrong"
        }
    }

    /// One sentence saying what happened and what to do.
    public var message: String {
        switch self {
        case .offline: "No connection right now. Yardages and scoring still work; this will load when you're back online."
        case .signedOut: "Your session ended. Sign in again on the Me tab."
        case .server: "www.milesgrant.golf isn't answering right now. Try again in a minute."
        case .other(let m): m
        }
    }
}

public extension Round {
    /// "18 holes", "Front 9", "Back 9", "9 holes", "Partial round".
    var displayTitle: String {
        switch RoundType(rawValue: round_type) {
        case .all18: "18 holes"
        case .front9: "Front 9"
        case .back9: "Back 9"
        case .nine: "9 holes"
        case .partial: "Partial round"
        case .open, nil: "Round"
        }
    }

    /// When the round was played (finish time, else start time). The Worker stores ISO 8601 strings,
    /// usually with milliseconds.
    var playedAt: Date? {
        guard let s = end_time ?? start_time else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
