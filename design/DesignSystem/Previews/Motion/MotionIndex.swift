#if DEBUG
import SwiftUI

struct MotionIndex: View {
    let selectedID: String
    let reviews: MotionReviews
    @State var collection: MotionCollection
    let choose: (MotionCollection, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var expanded = Set<MotionGroup>()
    private var items: [MotionExample] { collection.items }
    private enum Filter: String, CaseIterable {
        case all = "Все", unseen = "Без оценки", revise = "Доработать", accepted = "Принято"
        func includes(_ mark: MotionDecision?) -> Bool {
            switch self {
            case .all: true
            case .unseen: mark == nil
            case .revise: mark?.status == .revise
            case .accepted: mark?.status == .accepted
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: collection == .essentials ? "Каталог" : "Все примеры")
                    .meminaText(.screenTitle)
                Spacer()
                MotionIconButton("x", "Закрыть") { dismiss() }
            }
            HStack {
                let count = items.filter { reviews.marks[$0.id] != nil }.count
                Text(verbatim: "Оценено \(count) из \(items.count)").motionCaption()
                Spacer()
                Button {
                    search = ""
                    filter = .all
                    collection = collection == .essentials ? .full : .essentials
                } label: {
                    HStack(spacing: 4) {
                        if collection == .full { T3LoginIcon(name: "chevron-left", size: 15) }
                        Text(verbatim: collection == .essentials ? "Все примеры" : "Основные")
                        if collection == .essentials { T3LoginIcon(name: "chevron-right", size: 15) }
                    }.meminaText(.navigation)
                        .foregroundStyle(MeminaT3.link).frame(minHeight: 44).contentShape(.rect)
                }.accessibilityIdentifier("motion-switch-collection")
            }
            if collection == .essentials { essentials } else { fullCatalogue }
        }.padding(.horizontal, 16).padding(.top, 16)
            .foregroundStyle(MeminaT3.text).presentationBackground(MeminaT3.background)
    }

    private var essentials: some View {
        let items = MotionCollection.essentials.items
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    let item = items[i]
                    let selected = item.id == selectedID
                    if i > 0 { Divider().padding(.leading, 50) }
                    Button { choose(.essentials, i) } label: {
                        HStack(spacing: 12) {
                            Text(verbatim: String(format: "%02d", i + 1))
                                .meminaText(.navigation).monospacedDigit()
                                .foregroundStyle(selected ? MeminaT3.link : MeminaT3.muted)
                                .frame(width: 24)
                            Text(verbatim: MotionCollection.essentials.title(for: item))
                                .meminaText(.item)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if let mark = reviews.marks[item.id] {
                                T3LoginIcon(name: mark.status == .accepted ? "check" : "pencil", size: 17)
                                    .foregroundStyle(mark.status == .accepted ? MeminaT3.success : MeminaT3.warning)
                                    .accessibilityHidden(false)
                                    .accessibilityLabel(mark.status == .accepted ? "Принято" : "Доработать")
                            } else if selected {
                                T3LoginIcon(name: "play", size: 16)
                            }
                        }.foregroundStyle(selected ? MeminaT3.link : MeminaT3.text)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .frame(minHeight: 48).contentShape(.rect)
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("motion-open-" + item.id)
                }
            }.meminaPanel().padding(.bottom, 12)
        }.scrollBounceBehavior(.basedOnSize)
    }

    private var fullCatalogue: some View {
        let items = MotionCollection.full.items
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = items.indices.filter { i in
            let item = items[i]
            guard filter.includes(reviews.marks[item.id]) else { return false }
            if let number = Int(query) { return number == i + 1 }
            return query.isEmpty
                || item.title.localizedCaseInsensitiveContains(query)
                || item.group.rawValue.localizedCaseInsensitiveContains(query)
                || item.id.localizedCaseInsensitiveContains(query)
                || reviews.marks[item.id]?.note.localizedCaseInsensitiveContains(query) == true
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                T3LoginIcon(name: "search").foregroundStyle(MeminaT3.muted)
                TextField("Название или номер", text: $search)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("motion-find")
                if !search.isEmpty { MotionIconButton("x", "Очистить") { search = "" } }
            }.padding(.horizontal, 12).frame(minHeight: 46).meminaPanel(radius: 12).padding(.top, 6)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Filter.allCases, id: \.self) { value in
                        MotionPill(title: value.rawValue, selected: value == filter) { filter = value }
                    }
                }
            }.scrollIndicators(.hidden)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if matches.isEmpty {
                        Text(verbatim: query.isEmpty ? "В этом разделе пока пусто" : "Нет совпадений")
                            .motionCaption().padding(.vertical, 30)
                    }
                    ForEach(MotionGroup.allCases) { group in
                        let indices = matches.filter { items[$0].group == group }
                        if !indices.isEmpty {
                            section(group, indices: indices, forceOpen: !query.isEmpty || filter == .revise || filter == .accepted)
                        }
                    }
                }.padding(.bottom, 22)
            }.scrollDismissesKeyboard(.immediately)
        }
    }

    private func section(_ group: MotionGroup, indices: [Int], forceOpen: Bool) -> some View {
        let items = MotionCollection.full.items
        let open = forceOpen || expanded.contains(group)
        let done = indices.filter { reviews.marks[items[$0].id] != nil }.count
        return VStack(spacing: 0) {
            Button {
                if open { expanded.remove(group) } else { expanded.insert(group) }
            } label: {
                HStack(spacing: 12) {
                    T3LoginIcon(name: group.icon, size: 19).foregroundStyle(MeminaT3.link)
                    Text(verbatim: group.rawValue).meminaText(.item)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Text(verbatim: "\(done)/\(indices.count)").motionCaption().monospacedDigit()
                    if !forceOpen { T3LoginIcon(name: open ? "chevron-up" : "chevron-down", size: 16) }
                }.padding(.horizontal, 14).frame(minHeight: 58).contentShape(.rect)
            }.disabled(forceOpen)
            if open {
                ForEach(indices, id: \.self) { i in
                    Divider().padding(.leading, 14)
                    let item = items[i]
                    Button { choose(.full, i) } label: {
                        HStack(spacing: 12) {
                            Text(verbatim: String(format: "%02d", i + 1)).motionCaption().monospacedDigit()
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: item.title).meminaText(.navigation)
                                if let mark = reviews.marks[item.id] {
                                    if item.hasVariants { Text(verbatim: mark.variant.title).motionCaption() }
                                    if !mark.note.isEmpty { Text(verbatim: mark.note).motionCaption() }
                                }
                            }.multilineTextAlignment(.leading)
                            Spacer()
                            if let mark = reviews.marks[item.id] {
                                T3LoginIcon(name: mark.status == .accepted ? "check" : "pencil", size: 16)
                                    .foregroundStyle(mark.status == .accepted ? MeminaT3.success : MeminaT3.warning)
                                    .accessibilityHidden(false)
                                    .accessibilityLabel(mark.status == .accepted ? "Принято" : "Доработать")
                            }
                        }.padding(.vertical, 9).padding(.horizontal, 14).frame(minHeight: 50).contentShape(.rect)
                            .foregroundStyle(item.id == selectedID ? MeminaT3.link : MeminaT3.text)
                    }.accessibilityIdentifier("motion-open-" + item.id)
                }
            }
        }.meminaPanel()
    }
}

struct MotionReviewForm: View {
    let item: MotionExample
    let title: String
    let variant: MotionVariant
    let previous: MotionDecision?
    let save: (MotionDecision?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var note: String

    init(item: MotionExample, title: String, variant: MotionVariant, previous: MotionDecision?, save: @escaping (MotionDecision?) -> Void) {
        self.item = item
        self.title = title
        self.variant = variant
        self.previous = previous
        self.save = save
        _note = State(initialValue: previous?.note ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(verbatim: title).meminaText(.title)
                    Spacer()
                    MotionIconButton("x", "Закрыть") { dismiss() }
                }
                if item.hasVariants {
                    Text(verbatim: "Вариант «\(variant.title)»").foregroundStyle(MeminaT3.link)
                }
                TextField("Что изменить или оставить", text: $note, axis: .vertical)
                    .lineLimit(2...5).padding(14).meminaPanel().accessibilityIdentifier("motion-note")
                Button { record(.accepted) } label: {
                    Text(verbatim: "Принять").foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(MeminaT3.primary, in: .rect(cornerRadius: 12))
                }.accessibilityIdentifier("motion-accept")
                Button { record(.revise) } label: {
                    Text(verbatim: "Доработать").frame(maxWidth: .infinity, minHeight: 48).meminaPanel(radius: 12)
                }.accessibilityIdentifier("motion-revise")
                if previous != nil {
                    Button { save(nil) } label: {
                        Text(verbatim: "Снять оценку").foregroundStyle(MeminaT3.muted).frame(maxWidth: .infinity, minHeight: 44)
                    }.accessibilityIdentifier("motion-unmark")
                }
                Text(verbatim: "Оценка сохраняется только в каталоге.").motionCaption()
            }.padding(20)
        }.scrollDismissesKeyboard(.interactively)
            .foregroundStyle(MeminaT3.text).presentationBackground(MeminaT3.background)
    }

    private func record(_ status: MotionDecision.Status) {
        save(.init(status: status, variant: variant, note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}
#endif
