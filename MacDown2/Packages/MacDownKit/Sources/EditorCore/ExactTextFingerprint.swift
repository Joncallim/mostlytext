import FileCore
import Foundation

/// An immutable snapshot for Find. A shared String is cheap to retain until
/// the next publication or dismissal. Exact equality distinguishes U+00C5
/// from U+212B without hashing the entire buffer on every view update.
public struct ExactTextFingerprint: Hashable, Sendable, CustomStringConvertible {
    let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var utf16Length: Int {
        text.utf16.count
    }

    public var description: String {
        "ExactTextFingerprint(utf16Length: \(utf16Length))"
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text.isExactlyEqual(to: rhs.text)
    }

    public func hash(into hasher: inout Hasher) {
        // A hash may collide for canonical equivalents. Only literal equality
        // decides whether a match still belongs to the live text.
        hasher.combine(text)
    }
}
