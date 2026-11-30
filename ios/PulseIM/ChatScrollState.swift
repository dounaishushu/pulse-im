import Foundation

/// One immutable sample: a composer wrap must not combine the old content
/// bottom with the new viewport height (or the other way around).
struct ChatViewportMetrics: Equatable {
    let bottomY: Double
    let contentHeight: Double
    let viewportHeight: Double

    init(bottomY: Double = 0, contentHeight: Double = 0, viewportHeight: Double = 0) {
        self.bottomY = bottomY; self.contentHeight = contentHeight; self.viewportHeight = viewportHeight
    }

    var isUsable: Bool {
        bottomY.isFinite && contentHeight.isFinite && viewportHeight.isFinite && contentHeight >= 0 && viewportHeight > 0
    }
}


/// A history prepend keeps the same pixel of the visible message at the top.
/// Absolute content coordinates remain valid when UIKit adjusts its offset.
struct ChatHistoryViewportAnchor {
    let messageID: Int
    let viewportY: Double
    let contentY: Double
    let contentOffset: Double
    let contentHeight: Double

    init?(messageID: Int, viewportY: Double, contentY: Double, contentOffset: Double, contentHeight: Double) {
        guard messageID > 0, viewportY.isFinite, contentY.isFinite, contentOffset.isFinite,
              contentHeight.isFinite, contentHeight > 0 else { return nil }
        self.messageID = messageID; self.viewportY = viewportY; self.contentY = contentY
        self.contentOffset = contentOffset; self.contentHeight = contentHeight
    }

    func restoredOffset(contentY: Double) -> Double? {
        let offset = contentY - viewportY
        return contentY.isFinite && offset.isFinite ? offset : nil
    }

    /// A prepended page can temporarily move its old lazy row out of the
    /// realized set. Move by the inserted extent, then refine using that row.
    func heightAdjustedOffset(contentHeight: Double) -> Double? {
        let offset = contentOffset + contentHeight - self.contentHeight
        return contentHeight.isFinite && contentHeight > 0 && offset.isFinite ? offset : nil
    }
}

/// Finger-up is not idle while the scroll view is still decelerating.
enum ChatHistoryScrollActivity {
    static func isIdle(readerDragging: Bool, tracking: Bool, dragging: Bool, decelerating: Bool) -> Bool {
        !readerDragging && !tracking && !dragging && !decelerating
    }
}

/// A live-message follow intent survives layout changes until a reader gesture
/// or navigation change supersedes it. Layout clamping alone never cancels it.
struct ChatLatestScrollState {
    private(set) var revision = UUID()
    private(set) var navigation: UUID?
    private(set) var followsLatest = false
    private(set) var readerPaused = false
    private(set) var readerDragging = false

    mutating func follow(navigation: UUID) -> UUID? {
        guard !readerPaused else { return nil }
        revision = UUID(); self.navigation = navigation; followsLatest = true
        return revision
    }

    mutating func pause() {
        revision = UUID(); navigation = nil; followsLatest = false; readerDragging = false
    }

    mutating func beginReaderGesture() {
        guard !readerDragging else { return }
        pause(); readerPaused = true; readerDragging = true
    }

    mutating func endReaderGesture() { readerDragging = false }

    mutating func resumeForUserAction() {
        pause(); readerPaused = false
    }

    /// Focusing this chat's composer is an explicit request to type at the
    /// latest messages. Keyboard notifications alone do not express that intent.
    @discardableResult mutating func resumeForComposerFocus(focused: Bool, mayScroll: Bool) -> Bool {
        guard focused, mayScroll else { return false }
        resumeForUserAction()
        return true
    }

    mutating func observeReaderPosition(bottomY: Double, viewportHeight: Double) -> Bool {
        guard readerPaused, !readerDragging, bottomY.isFinite, viewportHeight.isFinite,
              viewportHeight > 0, bottomY >= -2, bottomY <= viewportHeight + 2 else { return false }
        readerPaused = false
        return true
    }

    func accepts(_ request: UUID, navigation: UUID, mayScroll: Bool, navigationProtected: Bool) -> Bool {
        followsLatest && !readerPaused && revision == request && self.navigation == navigation && mayScroll && !navigationProtected
    }

    func needsLayoutCorrection(bottomY: Double, viewportHeight: Double, navigation: UUID,
                               mayScroll: Bool, navigationProtected: Bool) -> Bool {
        accepts(revision, navigation: navigation, mayScroll: mayScroll, navigationProtected: navigationProtected)
            && bottomY.isFinite && viewportHeight.isFinite && viewportHeight > 0
            && (bottomY < -2 || bottomY > viewportHeight + 2)
    }

    func needsLayoutCorrection(viewport: ChatViewportMetrics, navigation: UUID,
                               mayScroll: Bool, navigationProtected: Bool) -> Bool {
        guard accepts(revision, navigation: navigation, mayScroll: mayScroll, navigationProtected: navigationProtected),
              viewport.isUsable else { return false }
        if viewport.contentHeight > viewport.viewportHeight + 2 {
            // Growing and shrinking the composer both retain the actual bottom.
            return abs(viewport.bottomY - viewport.viewportHeight) > 2
        }
        // A short history stays at the top instead of chasing an impossible
        // bottom alignment; still recover if it is completely out of view.
        return viewport.bottomY < -2 || viewport.bottomY > viewport.viewportHeight + 2
    }

    /// Keyboard resizing is independent of receiving or sending a message.
    /// Only a reader gesture or explicit history navigation may hold its position.
    func allowsKeyboardCorrection(mayScroll: Bool, navigationProtected: Bool) -> Bool {
        mayScroll && !navigationProtected && !readerPaused && !readerDragging
    }

    /// Viewport observation is read-only. A queued history-page restore
    /// may move the viewport only while that reader intent is still current.
    func allowsHistoryRestoration(mayScroll: Bool, navigationProtected: Bool) -> Bool {
        mayScroll && readerPaused && !readerDragging && !navigationProtected
    }

    static func shouldFollowNewMessage(previousLastID: Int, newestID: Int, mayScroll: Bool,
                                       navigationProtected: Bool, readingHistory: Bool) -> Bool {
        mayScroll && !navigationProtected && !readingHistory && newestID > previousLastID
    }
}
