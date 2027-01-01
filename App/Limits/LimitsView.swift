import SwiftUI
import ThresholdKit

/// The Limits tab: one card per limit, in the user's order.
struct LimitsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var width
    @State private var path: [UUID] = []
    @State private var deleted: Deleted?

    struct Deleted: Equatable {
        var rule: Rule
        var index: Int
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.statuses.isEmpty { LimitsEmptyView() } else { list }
            }
            .background(Palette.ground)
            .navigationTitle(Text("Limits"))
            // On an iPad the bar at the top already says it, and the large title would stand far from the cards.
            .toolbar(removing: width == .regular ? .title : nil)
            .navigationBarTitleDisplayMode(width == .regular ? .inline : .large)
            .navigationDestination(for: UUID.self) { RuleDetailScreen(id: $0) }
            .toolbar {
                if model.statuses.count > 1 { ToolbarItem(placement: .topBarLeading) { EditButton() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.sheet = .ruleCatalog } label: { Label("Add a limit", systemImage: "plus") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let deleted { LimitUndoBar(undo: { restore(deleted) }, close: { self.deleted = nil }).id(deleted.rule.id) }
            }
            .animation(.snappy, value: deleted)
        }
    }

    private var list: some View {
        List {
            ForEach(model.statuses) { status in
                NavigationLink(value: status.id) { LimitCard(rule: status.rule, evaluation: status.evaluation) }
                    .navigationLinkIndicatorVisibility(.hidden)
                    .padding(16)
                    .background(Palette.surface, in: .rect(cornerRadius: 20))
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { delete(status.rule) } label: { Label("Delete", systemImage: "trash") }
                    }
                    .swipeActions(edge: .leading) { pinButton(status.rule).tint(Palette.secondary) }
                    .contextMenu {
                        pinButton(status.rule)
                        Button { router.sheet = .ruleEditor(status.rule) } label: { Label("Edit", systemImage: "pencil") }
                        Button(role: .destructive) { delete(status.rule) } label: { Label("Delete", systemImage: "trash") }
                    }
            }
            .onMove { model.moveRules(from: $0, to: $1) }
            .onDelete { offsets in if let i = offsets.first { delete(model.statuses[i].rule) } }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func pinButton(_ rule: Rule) -> some View {
        Button {
            var rule = rule
            rule.isPinned.toggle()
            model.save(rule)
        } label: {
            if rule.isPinned { Label("Unpin from Home", systemImage: "pin.slash") } else { Label("Pin on Home", systemImage: "pin") }
        }
    }

    private func delete(_ rule: Rule) {
        guard let index = model.rules.firstIndex(where: { $0.id == rule.id }) else { return }
        deleted = Deleted(rule: rule, index: index)
        model.deleteRule(rule.id)
        AccessibilityNotification.Announcement(String(localized: "Limit deleted")).post()
    }

    private func restore(_ item: Deleted) {
        deleted = nil
        model.save(item.rule)
        let last = model.rules.count - 1
        if item.index < last { model.moveRules(from: IndexSet(integer: last), to: item.index) }
    }
}

/// Stays eight seconds, or until it is closed when VoiceOver needs the time to reach it.
private struct LimitUndoBar: View {
    var undo: () -> Void
    var close: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        HStack(spacing: 16) {
            Text("Limit deleted").foregroundStyle(Palette.ink)
            Button(action: undo) { Text("Undo").fontWeight(.semibold) }
            if voiceOver { Button(role: .close, action: close) }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task {
            guard !voiceOver else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { close() }
        }
    }
}

/// Explains what a limit is, and offers the three most likely ones.
private struct LimitsEmptyView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("A limit counts your days in a country and tells you how many are left.")
                    .font(.title3)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    ForEach(model.suggestedPresets) { preset in LimitSuggestionRow(preset: preset) }
                }
                Button { router.sheet = .ruleCatalog } label: {
                    Text("See all the limits").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.glass)
            }
            .padding(16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct LimitSuggestionRow: View {
    var preset: RulePreset
    @Environment(AppModel.self) private var model

    var body: some View {
        let rule = preset.rule(for: model.familiarCountries.first)
        Button { withAnimation { model.save(rule) } } label: {
            HStack(spacing: 12) {
                Text(rule.flags).font(.title2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.displayName).font(.headline).foregroundStyle(Palette.ink)
                    Text(rule.windowText).font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Palette.ink).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .background(Palette.surface, in: .rect(cornerRadius: 20))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Adds this limit"))
    }
}

#if DEBUG
#Preview {
    let model = AppModel.shared
    model.loadDemo()
    return LimitsView().environment(model).environment(Router.shared)
}
#endif
