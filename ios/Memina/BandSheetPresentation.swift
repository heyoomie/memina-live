import SwiftUI

extension EnvironmentValues {
    @Entry var bandPresentationWidth: CGFloat = .infinity
    @Entry var bandModalClose: (@MainActor @Sendable () -> Void)?
}

/// Modal editors use the owned exit; standalone previews retain native dismissal.
@propertyWrapper
struct BandDismiss: DynamicProperty {
    @Environment(\.dismiss) private var native
    @Environment(\.bandModalClose) private var close
    var wrappedValue: () -> Void {
        { if let close { close() } else { native() } }
    }
}

struct BandSheetMarker: Identifiable {
    let id = false
}

/// Keep the native modal host still; animate only its backdrop and inset panel.
struct BandSheetModifier<Item: Identifiable, Sheet: View>: ViewModifier {
    @Binding var item: Item?
    var onDismiss: (() -> Void)?
    var compactHeight: CGFloat?
    var attached = false
    var ignoresKeyboard = false
    @ViewBuilder var content: (Item) -> Sheet
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.bandPresentationWidth) private var presentationWidth
    @State private var hostedItem: Item?
    @State private var hosted = false
    @State private var visible = false
    @State private var closing: Task<Void, Never>?

    func body(content base: Content) -> some View {
        base
            .fullScreenCover(isPresented: $hosted, onDismiss: didDismiss) {
                if let hostedItem {
                    BandModalSurface(compactHeight: compactHeight, attached: attached, ignoresKeyboard: ignoresKeyboard,
                                     content: { content(hostedItem).frame(maxWidth: presentationWidth).frame(maxWidth: .infinity) }, visible: $visible, close: requestClose)
                        .environment(\.dynamicTypeSize, typeSize)
                        .environment(\.meminaPieceReduceMotion, reduceMotion)
                        .environment(\.bandPresentationWidth, presentationWidth)
                        .environment(\.bandModalClose, requestClose)
                        .transaction { $0.disablesAnimations = false }
                        .task {
                            // Mount the transparent host before starting the owned transition.
                            do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                            guard item != nil else { return }
                            let animation = reduceMotion ? MeminaT3.transition : T3HomeMotion.transition
                            var transaction = Transaction(animation: animation)
                            transaction.disablesAnimations = false
                            withTransaction(transaction) { visible = true }
                        }
                }
            }
            .transaction(value: hosted) { transaction in
                transaction.disablesAnimations = true
                transaction.animation = nil
            }
            .onChange(of: item?.id, initial: true) { _, _ in synchronize() }
    }

    private func synchronize() {
        closing?.cancel()
        closing = nil
        if let item {
            hostedItem = item
            if hosted {
                withAnimation(T3HomeMotion.transition) { visible = true }
            } else {
                visible = false
                hosted = true
            }
        } else if hosted {
            withAnimation(T3HomeMotion.transition) { visible = false }
            closing = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(210)) } catch { return }
                guard !Task.isCancelled, item == nil else { return }
                hosted = false
                closing = nil
            }
        }
    }

    private func requestClose() { item = nil }

    private func didDismiss() {
        closing?.cancel()
        closing = nil
        hostedItem = nil
        visible = false
        item = nil
        onDismiss?()
    }
}
