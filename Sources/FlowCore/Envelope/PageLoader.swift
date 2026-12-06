import Foundation

/// Describes one fetch of a page.
public struct PageRequest: Sendable {
    public enum Kind: Sendable {
        case initial
        case refresh
        /// Requests the next page. `postback` is whatever the backend sent in the
        /// previous response's `pagination.postback`, echoed untouched.
        case nextPage(postback: JSONValue?)
        /// A fetch triggered by an `api` action; the payload is the action's raw object.
        case action(JSONValue)
    }

    public let pageID: String
    public let kind: Kind
    /// What this client can render, for a host that forwards it to the backend.
    /// `nil` describes a client that says nothing about itself, as 1.0.0 clients do.
    public let client: FlowClientInfo?

    public init(pageID: String, kind: Kind) {
        self.pageID = pageID
        self.kind = kind
        self.client = nil
    }

    /// Creates a request that carries what this client can render.
    public init(pageID: String, kind: Kind, client: FlowClientInfo?) {
        self.pageID = pageID
        self.kind = kind
        self.client = client
    }
}

/// What a client can render, for the backend to trim a response to.
///
/// It describes capabilities only. It deliberately carries no width or size: a
/// page lays itself out on the client for whatever container it gets, and a
/// change of container never sends a request, so a backend must not choose a
/// layout from this value. A host sends it however it likes, for example with
/// `headerFields`.
public struct FlowClientInfo: Sendable, Hashable, Codable {
    /// The newest schema version the client understands, for example `"1.1"`.
    public var schemaVersion: String
    /// The widget `type` strings the client has registered, sorted and unique.
    public var widgetTypes: [String]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case widgetTypes = "widget_types"
    }

    /// Creates a description; the widget types are sorted and de duplicated so equal clients compare equal.
    public init(schemaVersion: String = "1.1", widgetTypes: [String] = []) {
        self.schemaVersion = schemaVersion
        self.widgetTypes = Array(Set(widgetTypes)).sorted()
    }

    /// Decodes a description, sorting the widget types the same way the initialiser does.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decodeIfPresent(String.self, forKey: .schemaVersion) ?? "1.1",
            widgetTypes: try container.decodeIfPresent([String].self, forKey: .widgetTypes) ?? []
        )
    }

    /// Encodes the description with snake case keys.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(widgetTypes, forKey: .widgetTypes)
    }

    /// HTTP header fields carrying the description: `Flow-Schema-Version`, and
    /// `Flow-Widget-Types` as a comma separated list.
    public var headerFields: [String: String] {
        [
            "Flow-Schema-Version": schemaVersion,
            "Flow-Widget-Types": widgetTypes.joined(separator: ",")
        ]
    }
}

/// The host's networking, seen from Flow-UI's side.
///
/// Flow-UI ships no HTTP stack on purpose. The host implements this protocol with
/// whatever client it already has and returns raw response bytes; Flow-UI does the
/// decoding. This is the seam that keeps the framework portable.
public protocol PageLoader: Sendable {
    func loadPage(_ request: PageRequest) async throws -> Data
}
