import Foundation

/// Names the envelope elements the backend left unnamed.
///
/// `AnyWidget`, `SectionModel` and `PageModel` are all `Identifiable`, and widget
/// ids additionally key the host's widget state store and address `replace_widget`
/// and `remove_widget` mutations. So the fallback used when the backend omits `id`
/// has to satisfy two properties at once:
///
/// - **Stable.** Two decodes of the same bytes must produce the same id. A random
///   fallback makes every refresh look like a completely new list to `ForEach`,
///   so SwiftUI throws the page away and rebuilds it rather than diffing it,
///   discarding scroll position and in flight image loads on the way.
/// - **Unique.** Two different elements in one response must never collide, or
///   `ForEach` renders incorrectly and mutations resolve to an arbitrary match.
///
/// A coding path is already exactly that: it names one position in the response
/// and nothing else, and the decoder hands us one for free.
///
/// Backends should still send real ids for anything interactive or replaceable.
/// This is the floor, not a replacement.
enum FlowIdentity {
    /// Builds `"<prefix>@<dotted coding path>"`, for example
    /// `"image_text_card@page.sections.0.widgets.2"`.
    static func positional(_ prefix: String, in codingPath: [CodingKey]) -> String {
        let path = codingPath
            .map { key in key.intValue.map(String.init) ?? key.stringValue }
            .joined(separator: ".")
        return path.isEmpty ? prefix : "\(prefix)@\(path)"
    }
}

/// Makes a collection of widget ids unique, renaming collisions rather than
/// letting them corrupt rendering.
struct WidgetIdentifierDeduplicator {
    private var seen: Set<String> = []
    private let diagnostics: DecodeDiagnostics?

    init(diagnostics: DecodeDiagnostics?) {
        self.diagnostics = diagnostics
    }

    /// Returns `id` when it is still free, otherwise a suffixed variant, recording
    /// the collision so the debug console can surface it.
    mutating func claim(_ id: String, type: String, at path: String) -> String {
        if seen.insert(id).inserted {
            return id
        }
        var counter = 2
        var candidate = "\(id)#\(counter)"
        while !seen.insert(candidate).inserted {
            counter += 1
            candidate = "\(id)#\(counter)"
        }
        diagnostics?.record(
            .duplicateID,
            widgetType: type,
            path: path,
            message: "Duplicate widget id '\(id)', renamed to '\(candidate)'. "
                + "Ids must be unique within a page, and mutations targeting '\(id)' are ambiguous."
        )
        return candidate
    }
}

/// Makes a page's section ids unique, keeping the first claimant's id and
/// suffixing every later one.
///
/// Every id the page holds is reserved before anything is renamed, so a suffix
/// never takes an id the backend sent for another section: `[s, s, s#2]` becomes
/// `[s, s#3, s#2]`, not `[s, s#2, s#2#2]`.
struct SectionIdentifierDeduplicator {
    private var seen: Set<String> = []
    /// The ids the page holds, which no suffix may take.
    private let reserved: Set<String>
    private let diagnostics: DecodeDiagnostics?

    init(reserving ids: some Sequence<String>, diagnostics: DecodeDiagnostics?) {
        self.reserved = Set(ids)
        self.diagnostics = diagnostics
    }

    /// Returns `id` when it is still free, otherwise the first `id#2`, `id#3` and
    /// so on that is neither claimed nor reserved, recording a `duplicateSectionID`
    /// notice for the rename.
    mutating func claim(_ id: String, at path: String) -> String {
        if seen.insert(id).inserted {
            return id
        }
        var counter = 2
        var candidate = "\(id)#\(counter)"
        while reserved.contains(candidate) || !seen.insert(candidate).inserted {
            counter += 1
            candidate = "\(id)#\(counter)"
        }
        diagnostics?.recordNotice(FlowDecodeNotice(
            code: .duplicateSectionID,
            codingPath: path,
            message: "Duplicate section id '\(id)', renamed to '\(candidate)'. "
                + "Section ids must be unique within a page."
        ))
        return candidate
    }
}

public extension PageModel {
    /// Renames any section that shares an id with an earlier one, so `ForEach`
    /// identity stays sound across the page.
    ///
    /// Earlier sections always keep their ids. Applied when a page decodes, and by
    /// `PageStore` after appending a paginated response: the sections already on
    /// screen come first, so they keep their ids and only incoming ones are renamed,
    /// which keeps the state of everything on screen attached to it. A renamed
    /// section never takes an id another section of the page was sent with.
    mutating func makeSectionIdentifiersUnique(recordingTo diagnostics: DecodeDiagnostics? = nil) {
        var deduplicator = SectionIdentifierDeduplicator(reserving: sections.map(\.id), diagnostics: diagnostics)
        for index in sections.indices {
            sections[index].id = deduplicator.claim(sections[index].id, at: "sections.\(index)")
        }
    }

    /// Renames any widget that shares an id with an earlier one, so `ForEach`
    /// identity stays sound and mutations stay addressable.
    ///
    /// Applied automatically when a page decodes. `PageStore` applies it again
    /// after merging a paginated response, because two pages that were each
    /// internally consistent can still collide with one another.
    ///
    /// Widgets nested inside a payload, such as accordion items, are not visited:
    /// they are type erased behind `WidgetContent` and only ever iterated by their
    /// own parent, so their ids never have to be unique page wide.
    ///
    /// Unlike sections, a suffix may take an id a later widget was sent with,
    /// which that widget then gives up: `[w, w, w#2]` becomes `[w, w#2, w#2#2]`.
    /// That is how 1.0 named them, and widget ids are what mutations and widget
    /// state address, so the rule stays.
    mutating func makeWidgetIdentifiersUnique(recordingTo diagnostics: DecodeDiagnostics? = nil) {
        var deduplicator = WidgetIdentifierDeduplicator(diagnostics: diagnostics)

        if header != nil {
            deduplicate(&header!.widgets, at: "header", with: &deduplicator)
        }
        for index in sections.indices {
            if sections[index].header != nil {
                sections[index].header!.id = deduplicator.claim(
                    sections[index].header!.id,
                    type: sections[index].header!.type,
                    at: "sections.\(index).header"
                )
            }
            deduplicate(&sections[index].widgets, at: "sections.\(index)", with: &deduplicator)
        }
        if footer != nil {
            deduplicate(&footer!.widgets, at: "footer", with: &deduplicator)
        }
    }

    private func deduplicate(
        _ widgets: inout [AnyWidget],
        at path: String,
        with deduplicator: inout WidgetIdentifierDeduplicator
    ) {
        for index in widgets.indices {
            widgets[index].id = deduplicator.claim(
                widgets[index].id,
                type: widgets[index].type,
                at: "\(path).widgets.\(index)"
            )
        }
    }
}

package extension PageModel {
    /// Applies `mutation`, then makes section and widget ids unique again,
    /// renaming only what the mutation brought in.
    ///
    /// The page the mutation lands on already has unique ids, and state, scroll
    /// position and pending mutations are attached to them, so everything that
    /// was on the page before keeps its id and an incoming section or widget that
    /// collides with it takes the suffix. That holds wherever the incoming ones sit:
    /// `prepend_sections` puts them first, so ids are claimed by what was on the
    /// page first and by what came in after, not in document order. A whole new
    /// page from `replace_page` has nothing to keep and is claimed in document
    /// order, and a removal brings nothing in.
    mutating func apply(_ mutation: PageMutation, recordingTo diagnostics: DecodeDiagnostics?) {
        let incomingSections: Range<Int>
        var incomingSlots: Set<WidgetSlot> = []
        switch mutation {
        case .replacePage:
            apply(mutation)
            makeSectionIdentifiersUnique(recordingTo: diagnostics)
            makeWidgetIdentifiersUnique(recordingTo: diagnostics)
            return
        case .removeWidget:
            apply(mutation)
            return
        case .appendSections(let newSections):
            incomingSections = sections.count..<(sections.count + newSections.count)
        case .prependSections(let newSections):
            incomingSections = 0..<newSections.count
        case .replaceWidget(let id, _):
            incomingSections = 0..<0
            incomingSlots = Set(widgetSlots.filter { self[$0].id == id })
        }
        apply(mutation)
        claimIdentifiers(incomingSections: incomingSections, incomingSlots: incomingSlots, recordingTo: diagnostics)
    }
}

/// Where one widget sits on a page, in the terms `makeWidgetIdentifiersUnique` walks it.
private enum WidgetSlot: Hashable {
    case header(Int)
    case sectionHeader(Int)
    case section(Int, Int)
    case footer(Int)

    /// The section the slot belongs to, `nil` for the page header and footer.
    var sectionIndex: Int? {
        switch self {
        case .sectionHeader(let section), .section(let section, _): section
        case .header, .footer: nil
        }
    }

    /// The path a duplicate is reported under, the same one a decode reports.
    var path: String {
        switch self {
        case .header(let index): "header.widgets.\(index)"
        case .sectionHeader(let section): "sections.\(section).header"
        case .section(let section, let index): "sections.\(section).widgets.\(index)"
        case .footer(let index): "footer.widgets.\(index)"
        }
    }
}

private extension PageModel {
    /// Every widget slot in document order: page header, each section's header and
    /// widgets, page footer.
    var widgetSlots: [WidgetSlot] {
        var slots = (header?.widgets.indices).map { $0.map(WidgetSlot.header) } ?? []
        for section in sections.indices {
            if sections[section].header != nil {
                slots.append(.sectionHeader(section))
            }
            slots += sections[section].widgets.indices.map { WidgetSlot.section(section, $0) }
        }
        slots += (footer?.widgets.indices).map { $0.map(WidgetSlot.footer) } ?? []
        return slots
    }

    subscript(slot: WidgetSlot) -> AnyWidget {
        get {
            switch slot {
            case .header(let index): header!.widgets[index]
            case .sectionHeader(let section): sections[section].header!
            case .section(let section, let index): sections[section].widgets[index]
            case .footer(let index): footer!.widgets[index]
            }
        }
        set {
            switch slot {
            case .header(let index): header!.widgets[index] = newValue
            case .sectionHeader(let section): sections[section].header = newValue
            case .section(let section, let index): sections[section].widgets[index] = newValue
            case .footer(let index): footer!.widgets[index] = newValue
            }
        }
    }

    /// Claims the ids of what was on the page first, in document order, then the
    /// ids of what came in, so only incoming sections and widgets are renamed.
    mutating func claimIdentifiers(
        incomingSections: Range<Int>,
        incomingSlots: Set<WidgetSlot>,
        recordingTo diagnostics: DecodeDiagnostics?
    ) {
        let isIncomingSection = { (index: Int) in incomingSections.contains(index) }
        var sectionDeduplicator = SectionIdentifierDeduplicator(
            reserving: sections.map(\.id),
            diagnostics: diagnostics
        )
        let keptSections = sections.indices.filter { !isIncomingSection($0) }
        for index in keptSections + sections.indices.filter(isIncomingSection) {
            sections[index].id = sectionDeduplicator.claim(sections[index].id, at: "sections.\(index)")
        }

        let isIncomingSlot = { (slot: WidgetSlot) in
            incomingSlots.contains(slot) || slot.sectionIndex.map(isIncomingSection) == true
        }
        let slots = widgetSlots
        var widgetDeduplicator = WidgetIdentifierDeduplicator(diagnostics: diagnostics)
        for slot in slots.filter({ !isIncomingSlot($0) }) + slots.filter(isIncomingSlot) {
            self[slot].id = widgetDeduplicator.claim(self[slot].id, type: self[slot].type, at: slot.path)
        }
    }
}
