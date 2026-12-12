import AppKit
import Combine
import SwiftUI

/// Fit the wrapped content in a sheet. When the list grows past its cap, only
/// the list scrolls, keeping confirmation and cancellation in the same window.
struct ReviewScrollArea<Content: View>: View {
    let limit: CGFloat
    let reservedHeight: CGFloat
    private let content: Content

    init(limit: CGFloat, reservedHeight: CGFloat, @ViewBuilder content: () -> Content) {
        self.limit = limit
        self.reservedHeight = reservedHeight
        self.content = content()
    }

    @State private var contentHeight: CGFloat?
    @State private var parentHeight: CGFloat?
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @FocusState private var scrollFocused: Bool

    private var mainHeight: CGFloat {
        let parent = NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
        let window = parent?.contentLayoutRect.height ?? 700
        let screen = parent?.screen?.visibleFrame.height ?? NSScreen.main?.visibleFrame.height ?? window
        return min(window, screen)
    }

    var body: some View {
        let cap = min(limit, max(96, (parentHeight ?? mainHeight) - reservedHeight))
        let height = min(contentHeight ?? cap, cap)
        let overflow = max(0, (contentHeight ?? 0) - height)
        let more = offset + 1 < overflow

        VStack(spacing: 5) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        ceil(proxy.size.height)
                    } action: { value in
                        contentHeight = value
                    }
            }
            .frame(height: height)
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.visibleRect.minY
            } action: { _, value in
                offset = value
            }
            .focusable(overflow > 1, interactions: .edit)
            .focused($scrollFocused)
            // A report appears asynchronously after the sheet chooses its first key view.
            .task(id: overflow > 1) {
                guard overflow > 1 else { return }
                await Task.yield()
                if !Task.isCancelled { scrollFocused = true }
            }
            .onKeyPress(keys: [.downArrow, .upArrow, .pageDown, .pageUp, .home, .end]) { event in
                guard overflow > 1, event.modifiers.intersection([.command, .option, .shift, .control]).isEmpty else {
                    return .ignored
                }
                let page = max(24, height - 20)
                let next: CGFloat
                switch event.key {
                case .downArrow: next = offset + 24
                case .upArrow: next = offset - 24
                case .pageDown: next = offset + page
                case .pageUp: next = offset - page
                case .home: next = 0
                case .end: next = overflow
                default: return .ignored
                }
                position.scrollTo(y: min(max(0, next), overflow))
                return .handled
            }
            if overflow > 1 {
                // Keep this strip's height stable when the last line comes into view.
                Label("More below", systemImage: "arrow.down")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .opacity(more ? 1 : 0)
                    .accessibilityHidden(!more)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { notification in
            guard let window = notification.object as? NSWindow,
                  window.identifier?.rawValue.hasPrefix(WindowID.main) == true else { return }
            parentHeight = mainHeight
        }
    }
}
