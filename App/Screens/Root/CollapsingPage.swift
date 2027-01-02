import SwiftUI

/// A page with a big title. As it scrolls the title folds away, and the row under it moves up beside the avatar.
struct CollapsingPage<Field: View, Content: View>: View {
    let title: String
    /// Hides the big title, for a search in progress.
    var compact = false
    let tab: AppTab
    @ViewBuilder let field: Field
    @ViewBuilder let content: Content
    @State private var scrolled = false
    /// How much of the page the keyboard covers.
    @State private var keyboard: CGFloat = 0
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen

    private var folded: Bool { scrolled || compact }
    private let titleHeight: CGFloat = 62

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.top, screen.top + 18 + (compact ? 0 : titleHeight) + 48 + 32)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("top")
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -24 } action: { past in
                        withAnimation(Motion.bars) { scrolled = past }
                    }
            }
            .clearsBars(keyboard: keyboard)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .top) { header }
            .ignoresSafeArea(edges: .top)
            .ignoresSafeArea(.keyboard)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                // A keyboard that fades away ends with an empty frame.
                keyboard = frame.isEmpty ? 0 : max(screen.size.height - frame.minY, 0)
            }
            .background(.black)
            .animation(Motion.bars, value: compact)
            .onChange(of: router.scrollToTop) {
                if router.tab == tab { withAnimation(Motion.fade) { proxy.scrollTo("top", anchor: .top) } }
            }
        }
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            Text(title).type(34, .bold)
                .foregroundStyle(.white)
                .frame(height: titleHeight)
                .scaleEffect(folded ? 0.82 : 1, anchor: .leading)
                .opacity(folded ? 0 : 1)
                .offset(y: folded ? -titleHeight : 0)
                .accessibilityAddTraits(.isHeader)
            field
                .padding(.trailing, folded ? 48 : 0)
                .offset(y: folded ? 0 : titleHeight)
            ProfileButton()
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: folded ? 48 : titleHeight)
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, screen.top + 18)
        .frame(height: screen.top + 18 + (folded ? 48 : titleHeight + 48) + 26, alignment: .top)
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.96), location: 0), .init(color: .black.opacity(0.85), location: 0.6), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .background(.ultraThinMaterial.opacity(folded ? 1 : 0))
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .opacity(folded ? 1 : 0)
                .allowsHitTesting(false)
        }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var submit: () -> Void = {}
    /// Shows a back arrow while a search is on.
    var back: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            if let back {
                Button(action: back) {
                    Image(systemName: "arrow.left").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.secondary)
                        .frame(width: 26, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
            }
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Theme.placeholder))
                .type(15, .medium, em: -0.02)
                .foregroundStyle(.white)
                .focused(focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit(submit)
                .accessibilityIdentifier("search-field")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.secondary).frame(width: 30, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 16).padding(.trailing, 10)
        .frame(height: 48)
        .background(focused.wrappedValue ? Theme.fieldFocused : Theme.field, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { focused.wrappedValue = true }
        .animation(.easeInOut(duration: 0.22), value: focused.wrappedValue)
    }
}
