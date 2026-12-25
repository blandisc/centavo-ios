import SwiftUI

/// Opens the real thing a row is about, once the sheet it is in is gone. The list of the month sets it.
struct OpenNews {
    let action: (NewsPlace) -> Void
    func callAsFunction(_ place: NewsPlace) { action(place) }
}

extension EnvironmentValues {
    @Entry var openNews: OpenNews?
    /// A new charge opens with «Avisarme antes» in view, and no keyboard over it.
    @Entry var opensAtNotice = false
}

/// The two rows of Settings. They need nothing from there: only their section in the list.
struct NewsSettingsRow: View {
    var body: some View {
        NavigationLink { NewsView() } label: { IconRow("Novedades", systemImage: "newspaper") }
            .evenRow()
            .accessibilityIdentifier("ajustes-novedades")
        EverythingLink(identifier: "ajustes-todo-lo-que-hace")
    }
}

/// «Todo lo que hace Al día», from Settings and from «Novedades».
private struct EverythingLink: View {
    let identifier: String

    var body: some View {
        NavigationLink { EverythingView() } label: { IconRow("Todo lo que hace Al día", systemImage: "checklist") }
            .evenRow()
            .accessibilityIdentifier(identifier)
    }
}

/// Settings › Novedades: what each version brought, and the way to everything the app does.
struct NewsView: View {
    var body: some View {
        Form {
            Section {
                EverythingLink(identifier: "novedades-todo")
            }
            .listRowBackground(Theme.surface)
            ForEach(NewsBook.releases) { release in
                Section {
                    ForEach(release.items) { NewsLine(item: $0, saysTry: true) }
                    if release.items.isEmpty {
                        Text("Arreglos para que todo se anote bien.")
                            .font(.ticket(.footnote))
                            .foregroundStyle(Theme.muted)
                    }
                } header: {
                    Text(verbatim: "\(release.date) · \(release.version)").ticketCaption()
                }
                .listRowBackground(Theme.surface)
            }
        }
        .ticketForm()
        .navigationBarTitleDisplayMode(.inline)
        .ticketBarTitle("Novedades")
    }
}

/// «Todo lo que hace Al día», for whoever is getting to know it: each row opens the real thing.
struct EverythingView: View {
    var body: some View {
        Form {
            ForEach(NewsBook.everything.indices, id: \.self) { index in
                let group = NewsBook.everything[index]
                Section {
                    ForEach(group.items) { NewsLine(item: $0) }
                } header: {
                    Text(group.name).ticketCaption()
                }
                .listRowBackground(Theme.surface)
            }
        }
        .ticketForm()
        .navigationBarTitleDisplayMode(.inline)
        .ticketBarTitle("Todo lo que hace Al día")
    }
}

/// A row of either list.
private struct NewsLine: View {
    let item: NewsItem
    var saysTry = false
    @Environment(\.openNews) private var open

    var body: some View {
        NewsLink(item: item) { open?($0) } label: { NewsRow(item: item, saysTry: saysTry) }
            .buttonStyle(.plain)
            .listRowInsets(.vertical, Theme.Space.m)
            .accessibilityIdentifier("funcion-\(item.id)")
    }
}

/// What a tap on something new does: the mail, the page and the backup open right there; the rest,
/// over «Hoy», with `open`. It opens the real thing, ready to start, and writes nothing down.
struct NewsLink<Label: View>: View {
    let item: NewsItem
    let open: (NewsPlace) -> Void
    @ViewBuilder let label: Label

    var body: some View {
        switch item.place {
        case .report: ReportButton(identifier: "novedad-\(item.id)") { label }
        case .privacy: Link(destination: PrivacyPage.url()) { label }
        case .backup:
            // Its own arrow: the system's would be a second one.
            NavigationLink { Deferred { BackupSettingsView() } } label: { label }
                .navigationLinkIndicatorVisibility(.hidden)
        case .charges, .notice, .budget, .calendar, .categories, .expense, .wallet:
            Button { if let place = item.place { open(place) } } label: { label }
        case nil: label
        }
    }
}
