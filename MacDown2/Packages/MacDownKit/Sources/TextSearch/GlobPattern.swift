import Foundation

/// A minimal glob matcher backing `FolderSearchFilter`'s include/exclude
/// patterns (issue #112's "include/exclude glob filters"). Supports `*`
/// (any run of characters within one path segment — never crosses `/`) and
/// `**` (any run of characters, including across `/`), the same two
/// wildcards every comparable tool's own glob filter supports (`.gitignore`,
/// ripgrep `--glob`, VS Code's `files.exclude`). Deliberately does not
/// support `?`, character classes, or brace expansion: issue #112 asks for
/// "glob filters," not a full shell-glob grammar, and a small, exhaustively
/// tested matcher for exactly the two wildcards actually needed is safer
/// than a partial implementation of a larger one.
///
/// Matching is case-insensitive throughout (both `pattern` and `text` are
/// lowercased before matching), matching this package's own existing
/// case-insensitive-extension precedent (`FolderSearchFilter`'s original
/// `includedExtensions.lowercased()` handling) rather than introducing a
/// second, silently-different case convention.
struct GlobPattern: Sendable {
    private let tokens: [Token]
    private let usesPath: Bool

    init(_ pattern: String) {
        tokens = Self.tokenize(pattern.lowercased().precomposedStringWithCanonicalMapping)
        usesPath = pattern.unicodeScalars.contains("/")
    }

    func matches(_ path: IndexedPath) -> Bool {
        matches(usesPath ? path.relativePath : path.basename)
    }

    static func matches(pattern: String, text: String) -> Bool {
        GlobPattern(pattern).matches(text)
    }

    private enum Token: Equatable {
        case literal(Unicode.Scalar)
        case star
        case doubleStar
        /// `**/`: zero or more WHOLE directories (each ending in `/`), never part of a file name.
        case directories
    }

    private static func tokenize(_ pattern: String) -> [Token] {
        var tokens: [Token] = []
        // Unicode scalars, not `Character`s: a `/` followed by a combining mark is one `Character`, which made
        // `drafts/*.md` cross directories and `private/**` miss `private/\u{301}x.md`.
        let characters = Array(pattern.unicodeScalars)
        var index = 0
        while index < characters.count {
            if characters[index] == "*" {
                if index + 1 < characters.count, characters[index + 1] == "*" {
                    index += 2
                    // "**/" means "zero or more whole directories" -- the
                    // separator immediately after `**` is part of the
                    // wildcard itself, not a literal `/` the matched text
                    // must also contain (so "**/*.md" matches "README.md"
                    // at the root, not only a nested one). It is its own
                    // token: as an unrestricted `**` it let `**/foo.md`
                    // match `xfoo.md` and `src/**/config.json` match
                    // `src/notconfig.json`.
                    if index < characters.count, characters[index] == "/" {
                        tokens.append(.directories)
                        index += 1
                    } else {
                        tokens.append(.doubleStar)
                    }
                } else {
                    tokens.append(.star)
                    index += 1
                }
            } else {
                tokens.append(.literal(characters[index]))
                index += 1
            }
        }
        return tokens
    }

    /// At each token, keep exactly the reachable text prefixes. A * can
    /// consume another non-slash scalar, ** any scalar, and **/ either
    /// nothing or a prefix ending in a slash. No recursive backtracking
    /// when the user types several overlapping wildcards.
    private func matches(_ text: String) -> Bool {
        let scalars = Array(text.lowercased().precomposedStringWithCanonicalMapping.unicodeScalars)
        var reachable = [Bool](repeating: false, count: scalars.count + 1)
        reachable[0] = true
        for token in tokens {
            if Task.isCancelled {
                return false
            }
            var diagonal = reachable[0]
            var priorPrefix = diagonal
            if case .literal = token {
                reachable[0] = false
            }
            for (index, scalar) in scalars.enumerated() {
                let prior = reachable[index + 1]
                switch token {
                case let .literal(expected): reachable[index + 1] = diagonal && expected == scalar
                case .star: reachable[index + 1] = prior || (reachable[index] && scalar != "/")
                case .doubleStar: reachable[index + 1] = prior || reachable[index]
                case .directories: reachable[index + 1] = prior || (priorPrefix && scalar == "/")
                }
                diagonal = prior
                priorPrefix = priorPrefix || prior
            }
        }
        return reachable[scalars.count]
    }
}
