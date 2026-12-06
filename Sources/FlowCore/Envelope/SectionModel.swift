import Foundation

/// How a section arranges its widgets.
public struct SectionLayout: Codable, Hashable, Sendable {
    public enum Arrangement: String, Codable, Sendable {
        case vertical
        case carousel
        case grid

        /// Unknown strings fall back to `vertical` so old clients render new
        /// arrangements as a plain list instead of nothing.
        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Arrangement(rawValue: raw) ?? .vertical
        }
    }

    public var arrangement: Arrangement
    /// Grid column count, ignored by other arrangements. Defaults to 2.
    public var columns: Int?
    /// Spacing between widgets in points.
    public var itemSpacing: Double?
    /// Space around the whole section.
    public var insets: EdgeInsetsData?
    /// The narrowest a grid item may get in points: a grid shows as many columns as
    /// fit at this width, and never fewer than `columns`. Without it the grid keeps
    /// exactly `columns` at every width.
    public var minItemWidth: Double?

    private enum CodingKeys: String, CodingKey {
        case arrangement
        case columns
        case itemSpacing = "item_spacing"
        case insets
        case minItemWidth = "min_item_width"
    }

    public init(
        arrangement: Arrangement = .vertical,
        columns: Int? = nil,
        itemSpacing: Double? = nil,
        insets: EdgeInsetsData? = nil
    ) {
        self.arrangement = arrangement
        self.columns = columns
        self.itemSpacing = itemSpacing
        self.insets = insets
    }

    /// Creates a section layout whose grid column count follows the container width.
    public init(
        arrangement: Arrangement = .vertical,
        columns: Int? = nil,
        itemSpacing: Double? = nil,
        insets: EdgeInsetsData? = nil,
        minItemWidth: Double?
    ) {
        self.init(arrangement: arrangement, columns: columns, itemSpacing: itemSpacing, insets: insets)
        self.minItemWidth = minItemWidth
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        arrangement = try container.decodeIfPresent(Arrangement.self, forKey: .arrangement) ?? .vertical
        columns = try container.decodeIfPresent(Int.self, forKey: .columns)
        itemSpacing = try container.decodeIfPresent(Double.self, forKey: .itemSpacing)
        insets = try container.decodeIfPresent(EdgeInsetsData.self, forKey: .insets)
        let diagnostics = decoder.userInfo[.flowDiagnostics] as? DecodeDiagnostics
        minItemWidth = container.decodeLength(forKey: .minItemWidth, recordingTo: diagnostics)
    }
}

/// A group of widgets sharing one arrangement, with an optional pinned header widget.
public struct SectionModel: Identifiable, Decodable, Sendable {
    public var id: String
    public var layout: SectionLayout
    /// Rendered as a sticky header that pins while the section scrolls under it.
    public var header: AnyWidget?
    public var widgets: [AnyWidget]
    /// The pane this section shows in when its page splits; a page that does not
    /// split shows every section in document order whatever its pane.
    public var pane: FlowPane = .primary

    private enum CodingKeys: String, CodingKey {
        case id
        case layout
        case header
        case widgets
        case pane
    }

    public init(
        id: String,
        layout: SectionLayout = SectionLayout(),
        header: AnyWidget? = nil,
        widgets: [AnyWidget] = []
    ) {
        self.id = id
        self.layout = layout
        self.header = header
        self.widgets = widgets
    }

    /// Creates a section that names the pane it shows in when its page splits.
    public init(
        id: String,
        layout: SectionLayout = SectionLayout(),
        header: AnyWidget? = nil,
        widgets: [AnyWidget] = [],
        pane: FlowPane
    ) {
        self.init(id: id, layout: layout, header: header, widgets: widgets)
        self.pane = pane
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
            ?? FlowIdentity.positional("section", in: container.codingPath)
        layout = try container.decodeIfPresent(SectionLayout.self, forKey: .layout) ?? SectionLayout()
        header = try container.decodeIfPresent(AnyWidget.self, forKey: .header)
        widgets = try container.decodeIfPresent(LossyArray<AnyWidget>.self, forKey: .widgets)?.elements ?? []
        let diagnostics = decoder.userInfo[.flowDiagnostics] as? DecodeDiagnostics
        pane = container.decodeLeniently(FlowPane.self, forKey: .pane, recordingTo: diagnostics) ?? .primary
    }
}
