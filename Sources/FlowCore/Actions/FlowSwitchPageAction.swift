import Foundation

/// The payload of the built in `switch_page` action.
///
/// ```jsonc
/// { "type": "switch_page", "page_id": "reading_unread" }
/// ```
///
/// The page that owns the tapped widget loads `page_id` and shows it in place of
/// its current content: no new screen, no navigation change. It is meant for
/// filters, segments and tabs inside one page; a new screen is a deeplink.
///
/// `page_id` is optional at the decoding level so a malformed action never drops
/// the widget carrying it. An action without a usable `page_id` does nothing.
public struct FlowSwitchPageAction: Decodable, Hashable, Sendable {
    /// The action `type` string, `"switch_page"`.
    public static let type = "switch_page"

    /// The page to show in place, or `nil` when the action carried none, an empty
    /// string, or a value that is not a string.
    public let pageID: String?

    private enum CodingKeys: String, CodingKey {
        case pageID = "page_id"
    }

    /// Creates a payload; an empty id is stored as `nil`.
    public init(pageID: String?) {
        self.pageID = pageID?.isEmpty == false ? pageID : nil
    }

    /// Decodes leniently: a `page_id` that is missing, empty or not a string becomes `nil`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pageID: (try? container.decodeIfPresent(String.self, forKey: .pageID)) ?? nil)
    }
}
