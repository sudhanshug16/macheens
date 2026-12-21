import Foundation

public struct SSHConfigHost: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { alias }
    public let alias: String
    public let hostName: String?
    public let user: String?
    public let port: Int?

    public init(alias: String, hostName: String? = nil, user: String? = nil, port: Int? = nil) {
        self.alias = alias
        self.hostName = hostName
        self.user = user
        self.port = port
    }

    public var displayTarget: String {
        if let user, let hostName {
            return "\(user)@\(hostName)"
        }
        return alias
    }
}

public enum SSHConfigParser {
    public static func loadLocalHosts() -> [SSHConfigHost] {
        let configURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ssh/config")
        guard let content = try? String(contentsOf: configURL, encoding: .utf8) else {
            return []
        }
        return parse(content)
    }

    public static func parse(_ contents: String) -> [SSHConfigHost] {
        var hosts: [SSHConfigHost] = []
        var currentAliases: [String] = []
        var currentHostName: String?
        var currentUser: String?
        var currentPort: Int?

        func flushCurrent() {
            for alias in currentAliases {
                guard !alias.isEmpty,
                      !alias.contains("*"),
                      !alias.contains("?"),
                      !alias.hasPrefix("!") else {
                    continue
                }
                if !hosts.contains(where: { $0.alias == alias }) {
                    hosts.append(
                        SSHConfigHost(
                            alias: alias,
                            hostName: currentHostName,
                            user: currentUser,
                            port: currentPort
                        )
                    )
                }
            }
            currentAliases = []
            currentHostName = nil
            currentUser = nil
            currentPort = nil
        }

        for rawLine in contents.components(separatedBy: .newlines) {
            let trimmed = stripComment(from: rawLine).trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let (keyword, value) = splitKeyValue(trimmed)
            guard let keyword, let value else { continue }

            switch keyword.lowercased() {
            case "host":
                flushCurrent()
                currentAliases = value
                    .split(whereSeparator: { $0.isWhitespace })
                    .map(String.init)
            case "match":
                flushCurrent()
            case "hostname":
                if !currentAliases.isEmpty && currentHostName == nil {
                    currentHostName = value
                }
            case "user":
                if !currentAliases.isEmpty && currentUser == nil {
                    currentUser = value
                }
            case "port":
                if !currentAliases.isEmpty && currentPort == nil {
                    currentPort = Int(value)
                }
            default:
                break
            }
        }

        flushCurrent()
        return hosts
    }

    private static func stripComment(from line: String) -> String {
        if let hashIndex = line.firstIndex(of: "#") {
            return String(line[..<hashIndex])
        }
        return line
    }

    private static func splitKeyValue(_ line: String) -> (String?, String?) {
        if let eqIndex = line.firstIndex(of: "=") {
            let key = line[..<eqIndex].trimmingCharacters(in: .whitespaces)
            let val = line[line.index(after: eqIndex)...].trimmingCharacters(in: .whitespaces)
            return key.isEmpty || val.isEmpty ? (nil, nil) : (key, val)
        }
        guard let wsIndex = line.firstIndex(where: { $0.isWhitespace }) else {
            return (nil, nil)
        }
        let key = String(line[..<wsIndex])
        let val = line[wsIndex...].trimmingCharacters(in: .whitespaces)
        return key.isEmpty || val.isEmpty ? (nil, nil) : (key, val)
    }
}
