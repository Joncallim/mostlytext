import Foundation

public extension String {
    /// Scalar-for-scalar equality. Swift's `==` treats canonically equivalent
    /// strings (U+212B ANGSTROM SIGN and U+00C5, or a precomposed and a
    /// decomposed é) as equal, which is wrong wherever the exact authored text
    /// decides persistence, dirtiness or what to publish (#183 F02). Display
    /// and name comparisons should keep using `==`.
    func isExactlyEqual(to other: String) -> Bool {
        // Two values with the same 16-byte representation are the same string:
        // the same small-string bytes, or the same immutable storage object.
        // The editor publishes one value to both its model and its last-synced
        // copy, so this keeps the per-keystroke "has the model changed?" check
        // O(1) instead of a full-document comparison (#18).
        if Self.shareRepresentation(self, other) {
            return true
        }
        // NSString compares literal UTF-16 code units, with no canonical
        // equivalence. Swift strings contain only valid scalar sequences, so
        // equal UTF-16 units are exactly equal scalar sequences as well.
        // The UTF-8 view's element iterator is costly for NSString-backed
        // editor text: a 1 MiB same-source comparison can dominate a keystroke.
        return (self as NSString).isEqual(to: other)
    }
}

private extension String {
    static func shareRepresentation(_ lhs: String, _ rhs: String) -> Bool {
        Swift.withUnsafeBytes(of: lhs) { left in
            Swift.withUnsafeBytes(of: rhs) { right in left.elementsEqual(right) }
        }
    }
}
