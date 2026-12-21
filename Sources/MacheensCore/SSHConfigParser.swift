import Darwin
import Foundation

public struct SSHConfigHost: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { alias }
    public let alias: String
    public let hostName: String?
    public let user: String?
    public let port: Int?
    public let sourceLabel: String

    public init(
        alias: String,
        hostName: String? = nil,
        user: String? = nil,
        port: Int? = nil,
        sourceLabel: String = "~/.ssh/config"
    ) {
        self.alias = alias
        self.hostName = hostName
        self.user = user
        self.port = port
        self.sourceLabel = sourceLabel
    }

    public var displayTarget: String {
        var base: String
        if let user, let hostName {
            base = "\(user)@\(hostName)"
        } else if let hostName {
            base = hostName
        } else if let user {
            base = "\(user)@\(alias)"
        } else {
            base = alias
        }
        if let port, port != 22 {
            return "\(base):\(port)"
        }
        return base
    }
}

public enum SSHConfigParser {
    /// Loads hosts from `~/.ssh/config`, recursively following `Include` directives
    /// (including `~`, relative-to-`~/.ssh` paths, and glob patterns).
    public static func loadLocalHosts(
        configURL: URL? = nil,
        sshDirectory: URL? = nil
    ) -> [SSHConfigHost] {
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        let resolvedSSHDir = sshDirectory ?? homeDir.appendingPathComponent(".ssh", isDirectory: true)
        let rootURL = configURL ?? resolvedSSHDir.appendingPathComponent("config")

        var visited = Set<String>()
        var collected: [SSHConfigHost] = []
        var seenAliases = Set<String>()

        loadFile(
            at: rootURL,
            sshDirectory: resolvedSSHDir,
            homeDirectory: homeDir,
            visited: &visited,
            collected: &collected,
            seenAliases: &seenAliases
        )
        return collected
    }

    /// Parses a single SSH config string (without filesystem includes).
    public static func parse(_ contents: String, sourceLabel: String = "~/.ssh/config") -> [SSHConfigHost] {
        let result = parseSingleDocument(contents, sourceLabel: sourceLabel)
        return result.hosts
    }

    // MARK: - Recursive Include Loader

    private static func loadFile(
        at url: URL,
        sshDirectory: URL,
        homeDirectory: URL,
        visited: inout Set<String>,
        collected: inout [SSHConfigHost],
        seenAliases: inout Set<String>
    ) {
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard !visited.contains(canonical) else { return }
        visited.insert(canonical)

        guard let data = try? Data(contentsOf: url) else { return }
        let content = String(data: data, encoding: .utf8)
            ?? String(decoding: data, as: UTF8.self)

        let label = makeSourceLabel(for: url, sshDirectory: sshDirectory, homeDirectory: homeDirectory)
        let parsed = parseSingleDocument(content, sourceLabel: label)

        for host in parsed.hosts {
            if seenAliases.insert(host.alias).inserted {
                collected.append(host)
            }
        }

        for pattern in parsed.includePatterns {
            let expandedPaths = resolveIncludePaths(
                pattern: pattern,
                sshDirectory: sshDirectory,
                homeDirectory: homeDirectory
            )
            for path in expandedPaths {
                loadFile(
                    at: URL(fileURLWithPath: path),
                    sshDirectory: sshDirectory,
                    homeDirectory: homeDirectory,
                    visited: &visited,
                    collected: &collected,
                    seenAliases: &seenAliases
                )
            }
        }
    }

    private static func makeSourceLabel(for url: URL, sshDirectory: URL, homeDirectory: URL) -> String {
        let path = url.standardizedFileURL.path
        let sshPath = sshDirectory.standardizedFileURL.path
        if path == sshPath + "/config" {
            return "~/.ssh/config"
        }
        let homePath = homeDirectory.standardizedFileURL.path
        if path.hasPrefix(homePath + "/") {
            return "~" + String(path.dropFirst(homePath.count))
        }
        return url.lastPathComponent
    }

    private static func resolveIncludePaths(
        pattern: String,
        sshDirectory: URL,
        homeDirectory: URL
    ) -> [String] {
        let unquoted = pattern.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !unquoted.isEmpty else { return [] }

        let expanded: String
        if unquoted.hasPrefix("~/") {
            expanded = homeDirectory.path + "/" + String(unquoted.dropFirst(2))
        } else if unquoted.hasPrefix("/") {
            expanded = unquoted
        } else {
            // OpenSSH resolves relative Include paths relative to ~/.ssh
            expanded = sshDirectory.appendingPathComponent(unquoted).path
        }

        var gt = glob_t()
        defer { globfree(&gt) }
        let flags = GLOB_TILDE | GLOB_BRACE
        guard glob(expanded, flags, nil, &gt) == 0 else {
            if FileManager.default.fileExists(atPath: expanded) {
                return [expanded]
            }
            return []
        }

        var paths: [String] = []
        let count = Int(gt.gl_pathc)
        if let pathv = gt.gl_pathv {
            for i in 0..<count {
                if let cStr = pathv[i] {
                    let path = String(cString: cStr)
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue {
                        paths.append(path)
                    }
                }
            }
        }
        return paths.sorted()
    }

    // MARK: - Single-File Parser

    private struct ParsedDocument {
        let hosts: [SSHConfigHost]
        let includePatterns: [String]
    }

    private static func parseSingleDocument(_ contents: String, sourceLabel: String) -> ParsedDocument {
        var hosts: [SSHConfigHost] = []
        var includePatterns: [String] = []
        var currentAliases: [String] = []
        var currentHostName: String?
        var currentUser: String?
        var currentPort: Int?

        func flushCurrent() {
            for rawAlias in currentAliases {
                let alias = rawAlias.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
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
                            port: currentPort,
                            sourceLabel: sourceLabel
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
            let trimmed = stripComment(from: rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let (keyword, value) = splitKeyValue(trimmed)
            guard let keyword, let value else { continue }

            switch keyword.lowercased() {
            case "include":
                let tokens = splitRespectingQuotes(value)
                includePatterns.append(contentsOf: tokens)
            case "host":
                flushCurrent()
                currentAliases = splitRespectingQuotes(value)
            case "match":
                flushCurrent()
            case "hostname":
                if !currentAliases.isEmpty && currentHostName == nil {
                    currentHostName = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            case "user":
                if !currentAliases.isEmpty && currentUser == nil {
                    currentUser = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            case "port":
                if !currentAliases.isEmpty && currentPort == nil {
                    currentPort = Int(value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")))
                }
            default:
                break
            }
        }

        flushCurrent()
        return ParsedDocument(hosts: hosts, includePatterns: includePatterns)
    }

    private static func stripComment(from line: String) -> String {
        var inQuotes = false
        for idx in line.indices {
            let ch = line[idx]
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "#" && !inQuotes {
                return String(line[..<idx])
            }
        }
        return line
    }

    private static func splitKeyValue(_ line: String) -> (String?, String?) {
        // Handle both `Key Value` and `Key=Value` (or `Key = Value`)
        var firstDelimiter: String.Index?
        for idx in line.indices {
            let ch = line[idx]
            if ch.isWhitespace || ch == "=" {
                firstDelimiter = idx
                break
            }
        }
        guard let delim = firstDelimiter else { return (nil, nil) }
        let key = String(line[..<delim]).trimmingCharacters(in: .whitespaces)
        var remainder = line[delim...].trimmingCharacters(in: .whitespaces)
        if remainder.hasPrefix("=") {
            remainder = String(remainder.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return key.isEmpty || remainder.isEmpty ? (nil, nil) : (key, remainder)
    }

    private static func splitRespectingQuotes(_ input: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false

        for ch in input {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch.isWhitespace && !inQuotes {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }
}
