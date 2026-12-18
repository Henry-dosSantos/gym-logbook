import SwiftUI

/// The app's own card over a dimmed screen: a full-screen cover with a clear background and a card at the
/// bottom, the same idea as the plan card. Not a system sheet.
struct CardStage<Card: View>: View {
    var tall = false
    var backdropOpacity = 0.55
    let onDismiss: () -> Void
    @ViewBuilder var card: () -> Card
    @State private var visible = false
    @State private var closing = false
    @GestureState(resetTransaction: Transaction(animation: .smooth(duration: 0.24))) private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black.opacity(visible && !closing ? backdropOpacity * (1 - min(0.7, pull / max(geo.size.height, 1))) : 0)
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss() }
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                VStack(spacing: 0) {
                    Capsule()
                        .fill(tall ? Theme.mid : Color.white.opacity(0.8))
                        .frame(width: 40, height: 5)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background {
                            if tall {
                                UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                                    .fill(Theme.background)
                            }
                        }
                        .contentShape(Rectangle())
                        .accessibilityLabel("Dismiss")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { onDismiss() }
                    card()
                }
                .frame(maxWidth: 640, maxHeight: tall ? geo.size.height : nil, alignment: .bottom)
                .overlay(alignment: .top) {
                    GeometryReader { box in
                        Color.clear.frame(height: 48)
                            .contentShape(Rectangle())
                            .gesture(dismissDrag(height: box.size.height))
                            .accessibilityHidden(true)
                    }
                }
                .opacity(visible && !(closing && reduceMotion) ? 1 : 0)
                .offset(y: closing && !reduceMotion ? geo.size.height + 60 : pull)
                .frame(maxWidth: .infinity, alignment: .bottom)
            }
        }
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(.easeOut(duration: 0.18)) { visible = true }
        }
    }

    private func dismissDrag(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($pull) { value, offset, _ in
                offset = max(0, value.translation.height)
            }
            .onEnded { value in
                let distance = value.translation.height
                let threshold = min(96, max(52, height * 0.18))
                let flick = distance >= 38 && value.velocity.height > 520
                guard !closing, distance > abs(value.translation.width),
                      distance >= threshold || flick else { return }
                withAnimation(.easeOut(duration: reduceMotion ? 0.1 : 0.2)) {
                    closing = true
                } completion: {
                    onDismiss()
                }
            }
    }
}

private struct BoolCardCover<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    var tall: Bool
    var backdropOpacity: Double
    @ViewBuilder var card: () -> Card

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented) {
            CardStage(tall: tall, backdropOpacity: backdropOpacity, onDismiss: { isPresented = false }, card: card)
        }
        .transaction(value: isPresented) { $0.disablesAnimations = true }
    }
}

private struct ItemCardCover<Item: Identifiable, Card: View>: ViewModifier {
    @Binding var item: Item?
    var tall: Bool
    @ViewBuilder var card: (Item) -> Card

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $item) { value in
            CardStage(tall: tall, onDismiss: { item = nil }) { card(value) }
        }
        .transaction(value: item?.id) { $0.disablesAnimations = true }
    }
}

extension View {
    /// Presents `card` in the app's own bottom card.
    func cardCover<Card: View>(isPresented: Binding<Bool>, tall: Bool = false, backdropOpacity: Double = 0.55,
                               @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(BoolCardCover(isPresented: isPresented, tall: tall, backdropOpacity: backdropOpacity, card: card))
    }

    func cardCover<Item: Identifiable, Card: View>(item: Binding<Item?>, tall: Bool = false,
                                                   @ViewBuilder card: @escaping (Item) -> Card) -> some View {
        modifier(ItemCardCover(item: item, tall: tall, card: card))
    }
}

/// A short question. The confirming button is the same white primary as everywhere else.
struct ConfirmCard: View {
    let title: String
    var message: String? = nil
    let confirmTitle: String
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
                .fixedSize(horizontal: false, vertical: true)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(confirmTitle, action: confirm)
                .buttonStyle(.primary)
                .padding(.top, 4)
            Button("Cancel", action: cancel)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }
}

/// A name and one button, for naming a day or renaming.
struct PromptCard: View {
    let title: String
    var message: String? = nil
    let placeholder: String
    @Binding var text: String
    let actionTitle: String
    let action: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField(placeholder, text: $text)
                .font(.title3.weight(.semibold))
                .textInputAutocapitalization(.words)
                .padding(16)
                .background(Theme.tile, in: Theme.squircleSmall)
            Button(actionTitle, action: action)
                .buttonStyle(.primary)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", action: cancel)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }
}
