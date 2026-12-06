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
    /// The built in action types this version of the framework handles, sorted.
    ///
    /// A backend checks this list before it sends a built in type that older
    /// clients lack, such as `switch_page`: a client handles an action type it
    /// does not know by doing nothing.
    public static let builtInActionTypes: [String] = [
        "api",
        "dismiss",
        "open_bottom_sheet",
        "refresh_page",
        "switch_page",
        "toast"
    ]

    /// The schema version this version of the framework understands, `"1.1"`.
    /// Requests announce it unless a host passes another.
    public static let currentSchemaVersion = "1.1"

    /// The newest schema version the client understands, for example `"1.1"`.
    public var schemaVersion: String
    /// The widget `type` strings the client has registered, sorted and unique.
    ///
    /// Read only, so the order and uniqueness always hold: make a new value with
    /// an initializer to change it.
    public private(set) var widgetTypes: [String]
    /// The built in action `type` strings the client handles, sorted and unique.
    ///
    /// Empty when the description came from a client that does not list its
    /// action types, which a backend treats as "only the 1.0 built in types".
    /// Action types a host handles itself, such as `deeplink`, are not listed.
    /// Read only, like `widgetTypes`.
    public private(set) var actionTypes: [String]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case widgetTypes = "widget_types"
        case actionTypes = "action_types"
    }

    /// Creates a description of this client. The widget types are sorted and de
    /// duplicated so equal clients compare equal, and the action types are
    /// `builtInActionTypes`.
    public init(schemaVersion: String = FlowClientInfo.currentSchemaVersion, widgetTypes: [String] = []) {
        self.init(schemaVersion: schemaVersion, widgetTypes: widgetTypes, actionTypes: Self.builtInActionTypes)
    }

    /// Creates a description with an explicit list of action types, sorted and de
    /// duplicated like the widget types.
    public init(schemaVersion: String, widgetTypes: [String], actionTypes: [String]) {
        self.schemaVersion = schemaVersion
        self.widgetTypes = Array(Set(widgetTypes)).sorted()
        self.actionTypes = Array(Set(actionTypes)).sorted()
    }

    /// Decodes a description, sorting the lists the same way the initializers do.
    /// A missing `action_types` decodes as an empty list.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decodeIfPresent(String.self, forKey: .schemaVersion)
                ?? Self.currentSchemaVersion,
            widgetTypes: try container.decodeIfPresent([String].self, forKey: .widgetTypes) ?? [],
            actionTypes: try container.decodeIfPresent([String].self, forKey: .actionTypes) ?? []
        )
    }

    /// Encodes the description with snake case keys.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(widgetTypes, forKey: .widgetTypes)
        try container.encode(actionTypes, forKey: .actionTypes)
    }

    /// HTTP header fields carrying the description: `Flow-Schema-Version`, and
    /// `Flow-Widget-Types` and `Flow-Action-Types` as comma separated lists.
    public var headerFields: [String: String] {
        [
            "Flow-Schema-Version": schemaVersion,
            "Flow-Widget-Types": widgetTypes.joined(separator: ","),
            "Flow-Action-Types": actionTypes.joined(separator: ",")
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
