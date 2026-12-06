import Foundation

/// Something the decoder settled on its own that the backend should still hear about.
///
/// A notice never means content was lost. It reports a value that was ignored or
/// adjusted, such as an optional layout key of the wrong type or a section id that
/// had to be renamed, so the JSON can be fixed while the page keeps rendering.
public struct FlowDecodeNotice: Identifiable, Sendable {
    /// What kind of adjustment the decoder made.
    ///
    /// Codes are a struct with static members so later versions can add codes
    /// without breaking an exhaustive `switch` in a host.
    public struct Code: RawRepresentable, Hashable, Sendable {
        /// The stable identifier of the code, suitable for logs.
        public let rawValue: String

        /// Creates a code from its identifier.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        /// An optional key held a value this version cannot use, so the key was treated as absent.
        public static let keyIgnored = Code(rawValue: "key_ignored")
        /// A section claimed an id an earlier section already holds, so the later one was renamed.
        public static let duplicateSectionID = Code(rawValue: "duplicate_section_id")
        /// The page declares `layout.split` and also paginates. The split stays in
        /// the model, but the renderer shows the page as one column.
        public static let splitRefused = Code(rawValue: "split_refused")
    }

    /// A unique identity for list rendering in debugging tools.
    public let id = UUID()
    /// What the decoder did.
    public let code: Code
    /// The dotted path of the value the notice is about.
    public let codingPath: String
    /// A readable explanation that names the key and what to send instead.
    public let message: String

    /// Creates a notice.
    public init(code: Code, codingPath: String, message: String) {
        self.code = code
        self.codingPath = codingPath
        self.message = message
    }
}

extension KeyedDecodingContainer {
    /// Decodes an optional key that must never fail its parent: a value of the
    /// wrong shape becomes `nil` and a `keyIgnored` notice.
    ///
    /// Only keys added after 1.0.0 use this. Keys that shipped in 1.0.0 keep their
    /// strict decoding, because old clients depend on how they fail.
    func decodeLeniently<T: Decodable>(
        _ type: T.Type,
        forKey key: Key,
        recordingTo diagnostics: DecodeDiagnostics?
    ) -> T? {
        guard contains(key) else { return nil }
        do {
            return try decodeIfPresent(type, forKey: key)
        } catch {
            diagnostics?.recordNotice(
                .keyIgnored,
                codingPath: codingPath + [key],
                message: "Ignored '\(key.stringValue)': \(describeDecodingError(error))"
            )
            return nil
        }
    }

    /// Decodes an optional length in points that must be a finite number above zero,
    /// ignoring anything else with a `keyIgnored` notice.
    func decodeLength(forKey key: Key, recordingTo diagnostics: DecodeDiagnostics?) -> Double? {
        guard let value = decodeLeniently(Double.self, forKey: key, recordingTo: diagnostics) else {
            return nil
        }
        guard value.isFinite, value > 0 else {
            diagnostics?.recordNotice(
                .keyIgnored,
                codingPath: codingPath + [key],
                message: "Ignored '\(key.stringValue)': a length must be a number of points above zero, got \(value)"
            )
            return nil
        }
        return value
    }
}
