import Foundation

@main struct ChatScrollStateTests {
    enum Failure: Error { case assertion(String) }
    static func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        if !value() { throw Failure.assertion(message) }
    }
    static func composerFocusResumesLatest() throws {
        let navigation = UUID()
        var state = ChatLatestScrollState()
        guard let old = state.follow(navigation: navigation) else { throw Failure.assertion("initial follow rejected") }
        state.beginReaderGesture(); state.endReaderGesture()
        let pausedRevision = state.revision
        try check(!state.resumeForComposerFocus(focused: false, mayScroll: true), "dismissing a keyboard must not resume following")
        try check(!state.resumeForComposerFocus(focused: true, mayScroll: false), "another account or covered chat must not resume following")
        try check(state.readerPaused && state.revision == pausedRevision, "ignored focus events changed the reader's position")
        try check(state.resumeForComposerFocus(focused: true, mayScroll: true), "focusing the active composer must resume following after reading history")
        try check(!state.readerPaused && !state.readerDragging, "composer focus retained a history pause")
        try check(!state.accepts(old, navigation: navigation, mayScroll: true, navigationProtected: false), "composer focus accepted a stale pre-keyboard scroll")
        guard let keyboard = state.follow(navigation: navigation) else { throw Failure.assertion("composer focus still waits for sending a message") }
        try check(state.accepts(keyboard, navigation: navigation, mayScroll: true, navigationProtected: false), "keyboard follow request rejected")
        try check(state.needsLayoutCorrection(bottomY: 600, viewportHeight: 300, navigation: navigation,
            mayScroll: true, navigationProtected: false), "keyboard height change failed to keep the latest message visible")
        try check(state.needsLayoutCorrection(bottomY: -280, viewportHeight: 300, navigation: navigation,
            mayScroll: true, navigationProtected: false), "keyboard overscroll did not restore the latest message")
        try check(!state.resumeForComposerFocus(focused: false, mayScroll: true) && state.revision == keyboard,
            "focus loss cancelled a valid follow request")
        state.beginReaderGesture()
        try check(!state.accepts(keyboard, navigation: navigation, mayScroll: true, navigationProtected: false),
            "dragging history while typing did not cancel pending keyboard scrolling")
        try check(!state.allowsKeyboardCorrection(mayScroll: true, navigationProtected: false),
            "candidate bar resizing overrode a later reader gesture")
        state.endReaderGesture()
        try check(state.resumeForComposerFocus(focused: true, mayScroll: true), "reopening the composer failed to resume the latest messages")
        guard let reopened = state.follow(navigation: navigation) else { throw Failure.assertion("reopened composer follow rejected") }
        try check(!state.accepts(reopened, navigation: UUID(), mayScroll: true, navigationProtected: false), "a switched conversation accepted the old keyboard request")
        try check(!state.accepts(reopened, navigation: navigation, mayScroll: false, navigationProtected: false), "an inactive chat accepted a delayed keyboard request")
        try check(!state.accepts(reopened, navigation: navigation, mayScroll: true, navigationProtected: true), "a later history navigation was overwritten by keyboard scrolling")
    }

    static func historyRestorationRespectsKeyboardIntent() throws {
        let navigation = UUID()
        var state = ChatLatestScrollState()
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false), "initial viewport observation must not reposition a newly opened chat")
        state.beginReaderGesture(); state.endReaderGesture()
        try check(state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false), "a completed history read must allow preserving the visible row on page insertion")
        try check(!state.allowsHistoryRestoration(mayScroll: false, navigationProtected: false), "a covered or switched chat must not restore a row")
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: true), "history restoration must not override explicit reply navigation")
        try check(state.resumeForComposerFocus(focused: true, mayScroll: true), "keyboard focus did not resume latest intent")
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false), "a pending history layout must not override focus before the bottom scroll task starts")
        guard let keyboard = state.follow(navigation: navigation) else { throw Failure.assertion("keyboard bottom scroll rejected") }
        for (bottom, viewport) in [(2400.0, 740.0), (740.0, 430.0), (-280.0, 430.0), (3000.0, 430.0)] {
            try check(state.needsLayoutCorrection(bottomY: bottom, viewportHeight: viewport, navigation: navigation,
                mayScroll: true, navigationProtected: false), "opening, keyboard overscroll or loaded image left the latest messages outside the viewport")
        }
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false), "a visible-row update overrode active bottom following")
        try check(state.accepts(keyboard, navigation: navigation, mayScroll: true, navigationProtected: false), "passive geometry observations invalidated the latest scroll")
        state.beginReaderGesture(); state.endReaderGesture()
        try check(state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false), "a later reader gesture must resume history preservation")
        try check(!state.accepts(keyboard, navigation: navigation, mayScroll: true, navigationProtected: false), "a stale keyboard task jumped after the reader resumed history")
    }

    static func composerWrapUsesOneViewportSnapshot() throws {
        let navigation = UUID()
        var state = ChatLatestScrollState()
        guard let request = state.follow(navigation: navigation) else { throw Failure.assertion("initial follow rejected") }
        func needs(_ viewport: ChatViewportMetrics) -> Bool {
            state.needsLayoutCorrection(viewport: viewport, navigation: navigation, mayScroll: true, navigationProtected: false)
        }
        try check(!needs(ChatViewportMetrics()), "a pending first layout must not scroll with zero dimensions")
        try check(state.accepts(request, navigation: navigation, mayScroll: true, navigationProtected: false), "waiting for layout discarded the initial follow intent")
        try check(needs(ChatViewportMetrics(bottomY: 1200, contentHeight: 1200, viewportHeight: 430)), "the first usable long history must restore latest without sending")
        let oneLine = ChatViewportMetrics(bottomY: 430, contentHeight: 1200, viewportHeight: 430)
        let wrappedBeforeAdjustment = ChatViewportMetrics(bottomY: 430, contentHeight: 1200, viewportHeight: 408)
        let wrappedSettled = ChatViewportMetrics(bottomY: 408, contentHeight: 1200, viewportHeight: 408)
        try check(!needs(oneLine), "a settled one-line composer caused a correction")
        try check(needs(wrappedBeforeAdjustment), "wrapping hid the last line below the new viewport")
        try check(!needs(wrappedSettled), "a settled wrap triggered another history jump")
        try check(needs(ChatViewportMetrics(bottomY: 386, contentHeight: 1200, viewportHeight: 430)), "deleting wrapped lines failed to retain bottom as the viewport grew")
        try check(!needs(ChatViewportMetrics(bottomY: 431, contentHeight: 1200, viewportHeight: 430)), "subpixel rounding created a correction loop")
        try check(!needs(ChatViewportMetrics(bottomY: 130, contentHeight: 130, viewportHeight: 430)), "short histories were forced away from their top alignment")
        try check(needs(ChatViewportMetrics(bottomY: -100, contentHeight: 130, viewportHeight: 430)), "overscroll left a short history outside the viewport")
        for invalid in [ChatViewportMetrics(bottomY: .nan, contentHeight: 1200, viewportHeight: 430),
                        ChatViewportMetrics(bottomY: 800, contentHeight: .infinity, viewportHeight: 430),
                        ChatViewportMetrics(bottomY: 800, contentHeight: -1, viewportHeight: 430),
                        ChatViewportMetrics(bottomY: 800, contentHeight: 1200, viewportHeight: 0)] {
            try check(!needs(invalid), "an invalid transient layout triggered scrolling")
        }
        try check(!state.needsLayoutCorrection(viewport: wrappedBeforeAdjustment, navigation: UUID(), mayScroll: true, navigationProtected: false), "a different chat reused the keyboard layout request")
        try check(!state.needsLayoutCorrection(viewport: wrappedBeforeAdjustment, navigation: navigation, mayScroll: false, navigationProtected: false), "a covered chat reacted to a wrap")
        try check(!state.needsLayoutCorrection(viewport: wrappedBeforeAdjustment, navigation: navigation, mayScroll: true, navigationProtected: true), "wrapping overrode a located history message")
        state.beginReaderGesture(); state.endReaderGesture()
        try check(!needs(wrappedBeforeAdjustment), "wrapping interrupted a later reader gesture")
    }

    static func historyRestorationKeepsTheVisiblePixel() throws {
        guard let image = ChatHistoryViewportAnchor(messageID: 2, viewportY: -200,
            contentY: 1000, contentOffset: 1200, contentHeight: 3000) else {
            throw Failure.assertion("a partly visible image must provide an anchor")
        }
        guard let afterPrepend = image.restoredOffset(contentY: 1800) else {
            throw Failure.assertion("the prepended image coordinate was rejected")
        }
        try check(afterPrepend == 2000 && 1800 - afterPrepend == -200,
            "prepending history aligned the image's top instead of its original visible pixel")
        try check(image.heightAdjustedOffset(contentHeight: 3800) == afterPrepend,
            "an unrealized lazy row lost its position while waiting for a fresh measurement")
        try check(image.restoredOffset(contentY: 1812.5) == 2012.5,
            "final image heights were not refined from absolute content coordinates")
        // The calculation does not divide by viewport minus row height. It also
        // works for an image taller than, or exactly as tall as, the viewport.
        guard let tall = ChatHistoryViewportAnchor(messageID: 3, viewportY: -900,
            contentY: 500, contentOffset: 1400, contentHeight: 5000) else {
            throw Failure.assertion("tall image anchor rejected")
        }
        try check(tall.restoredOffset(contentY: 1750) == 2650, "a tall image snapped to its top")
        guard let inset = ChatHistoryViewportAnchor(messageID: 4, viewportY: 48,
            contentY: 28, contentOffset: -20, contentHeight: 700) else {
            throw Failure.assertion("an adjusted top inset must remain representable")
        }
        try check(inset.restoredOffset(contentY: 328) == 280, "a header or safe-area inset was lost")
        try check(inset.heightAdjustedOffset(contentHeight: 1000) == 280, "inset fallback changed coordinate systems")
        try check(image.restoredOffset(contentY: .nan) == nil && image.restoredOffset(contentY: .infinity) == nil,
            "invalid geometry must never reach setContentOffset")
        try check(image.heightAdjustedOffset(contentHeight: 0) == nil && image.heightAdjustedOffset(contentHeight: .infinity) == nil,
            "an invalid content extent must not create a fallback scroll")
        try check(ChatHistoryViewportAnchor(messageID: 0, viewportY: 0, contentY: 0, contentOffset: 0, contentHeight: 700) == nil,
            "a missing message must not become an anchor")
        try check(ChatHistoryViewportAnchor(messageID: 1, viewportY: .nan, contentY: 0, contentOffset: 0, contentHeight: 700) == nil,
            "an unmeasured row must not become an anchor")
    }

    static func historyPageWaitsForTheWholeGesture() throws {
        var state = ChatLatestScrollState()
        state.beginReaderGesture()
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false),
            "an older-page response still permits programmatic scrolling under a moving finger")
        try check(!ChatHistoryScrollActivity.isIdle(readerDragging: true, tracking: false, dragging: false, decelerating: false),
            "the SwiftUI gesture must finish even if UIKit has already ended its drag")
        state.endReaderGesture()
        try check(state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false),
            "ending the gesture discarded the history-restoration intent")
        for activity in [(true, false, false), (true, true, false), (false, false, true)] {
            try check(!ChatHistoryScrollActivity.isIdle(readerDragging: false, tracking: activity.0,
                dragging: activity.1, decelerating: activity.2), "finger-up restored a page before native scrolling became idle")
        }
        try check(ChatHistoryScrollActivity.isIdle(readerDragging: false, tracking: false, dragging: false, decelerating: false),
            "an already fetched page cannot be applied after scrolling finishes")
        _ = state.resumeForComposerFocus(focused: true, mayScroll: true)
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: false),
            "the queued page overrode a newer composer-focus intent")
        state.beginReaderGesture(); state.endReaderGesture()
        try check(!state.allowsHistoryRestoration(mayScroll: false, navigationProtected: false), "an inactive account restored old history")
        try check(!state.allowsHistoryRestoration(mayScroll: true, navigationProtected: true), "a search/reply target was overwritten by history restoration")
    }

    static func main() throws {
        let navigation = UUID()
        var state = ChatLatestScrollState()
        try check(state.allowsKeyboardCorrection(mayScroll: true, navigationProtected: false), "keyboard restoration must not wait for a sent message or an existing follow task")
        try check(!state.allowsKeyboardCorrection(mayScroll: false, navigationProtected: false), "inactive chat must not react to another screen's keyboard")
        try check(!state.allowsKeyboardCorrection(mayScroll: true, navigationProtected: true), "keyboard must retain an explicitly located history message")
        try check(!state.needsLayoutCorrection(bottomY: 900, viewportHeight: 600, navigation: navigation,
            mayScroll: true, navigationProtected: false), "a reader position must not move before a follow request")
        guard let initial = state.follow(navigation: navigation) else { throw Failure.assertion("initial follow rejected") }
        try check(state.accepts(initial, navigation: navigation, mayScroll: true, navigationProtected: false), "current follow request rejected")
        for (bottom, viewport) in [(1000.0, 600.0), (600.0, 300.0), (1500.0, 600.0)] {
            try check(state.needsLayoutCorrection(bottomY: bottom, viewportHeight: viewport, navigation: navigation,
                mayScroll: true, navigationProtected: false), "late media, keyboard or new row failed to retain bottom")
        }
        try check(!state.needsLayoutCorrection(bottomY: 600, viewportHeight: 600, navigation: navigation,
            mayScroll: true, navigationProtected: false), "a settled viewport must not create a correction loop")
        try check(!state.needsLayoutCorrection(bottomY: 601, viewportHeight: 600, navigation: navigation,
            mayScroll: true, navigationProtected: false), "subpixel rounding must not create a correction loop")
        try check(!state.needsLayoutCorrection(bottomY: 400, viewportHeight: 600, navigation: navigation,
            mayScroll: true, navigationProtected: false), "short histories must remain at the top")
        try check(state.needsLayoutCorrection(bottomY: -280, viewportHeight: 300, navigation: navigation,
            mayScroll: true, navigationProtected: false), "keyboard overscroll left every message above the visible viewport")
        try check(!state.needsLayoutCorrection(bottomY: -1, viewportHeight: 300, navigation: navigation,
            mayScroll: true, navigationProtected: false), "subpixel rounding above the viewport must not create a correction loop")
        try check(!state.needsLayoutCorrection(bottomY: .infinity, viewportHeight: 600, navigation: navigation,
            mayScroll: true, navigationProtected: false), "unmeasured geometry must not scroll")
        try check(!state.needsLayoutCorrection(bottomY: 900, viewportHeight: 0, navigation: navigation,
            mayScroll: true, navigationProtected: false), "zero-height viewport must not scroll")
        state.beginReaderGesture()
        let pausedRevision = state.revision
        state.beginReaderGesture()
        try check(state.revision == pausedRevision, "each drag update must not recreate the pause")
        try check(!state.accepts(initial, navigation: navigation, mayScroll: true, navigationProtected: false), "a drag failed to cancel queued scrolling")
        try check(state.follow(navigation: navigation) == nil, "a new message or late ACK restarted following while reading history")
        try check(!state.allowsKeyboardCorrection(mayScroll: true, navigationProtected: false), "a passive keyboard frame change while reading history must not jump to latest")
        try check(!state.observeReaderPosition(bottomY: 600, viewportHeight: 600), "following resumed before the reader finished dragging")
        state.endReaderGesture()
        for bottom in [-280.0, -3.0, 800.0, 3000.0, .infinity] {
            try check(!state.observeReaderPosition(bottomY: bottom, viewportHeight: 600), "new messages or delayed media resumed following above the bottom")
        }
        try check(!state.observeReaderPosition(bottomY: 0, viewportHeight: 0), "unmeasured geometry cleared the reader pause")
        state.pause()
        try check(state.readerPaused && state.follow(navigation: navigation) == nil, "backgrounding or opening a photo lost the reader pause")
        try check(!state.allowsKeyboardCorrection(mayScroll: true, navigationProtected: false), "returning from background must keep the reader's history pause")
        try check(state.observeReaderPosition(bottomY: 601, viewportHeight: 600), "manually reaching the bottom must resume following")
        guard let resumed = state.follow(navigation: navigation) else { throw Failure.assertion("bottom follow rejected") }
        try check(!state.accepts(initial, navigation: navigation, mayScroll: true, navigationProtected: false), "a superseded layout request was accepted")
        try check(state.accepts(resumed, navigation: navigation, mayScroll: true, navigationProtected: false), "following did not resume at the bottom")
        try check(!state.accepts(resumed, navigation: UUID(), mayScroll: true, navigationProtected: false), "navigation change reused an old scroll request")
        try check(!state.accepts(resumed, navigation: navigation, mayScroll: false, navigationProtected: false), "inactive account or photo preview still scrolled")
        try check(!state.accepts(resumed, navigation: navigation, mayScroll: true, navigationProtected: true), "scrolling overrode a located history message")
        state.beginReaderGesture(); state.endReaderGesture(); state.resumeForUserAction()
        try check(state.allowsKeyboardCorrection(mayScroll: true, navigationProtected: false), "explicit send or return-to-bottom must enable keyboard restoration again")
        guard let outgoing = state.follow(navigation: navigation) else { throw Failure.assertion("explicit send or return-to-bottom rejected") }
        try check(state.accepts(outgoing, navigation: navigation, mayScroll: true, navigationProtected: false), "an explicit user send failed to resume following")
        try check(ChatLatestScrollState.shouldFollowNewMessage(previousLastID: 50, newestID: 51, mayScroll: true, navigationProtected: false, readingHistory: false), "new messages at the bottom must follow")
        try check(!ChatLatestScrollState.shouldFollowNewMessage(previousLastID: 50, newestID: 51, mayScroll: true, navigationProtected: false, readingHistory: true), "live or sync messages must not pull down history")
        for newest in [49, 50] {
            try check(!ChatLatestScrollState.shouldFollowNewMessage(previousLastID: 50, newestID: newest, mayScroll: true, navigationProtected: false, readingHistory: false), "older pages or metadata refresh must not jump to the bottom")
        }
        try check(!ChatLatestScrollState.shouldFollowNewMessage(previousLastID: 50, newestID: 51, mayScroll: true, navigationProtected: true, readingHistory: false), "a sync response overrode explicit history navigation")
        try check(!ChatLatestScrollState.shouldFollowNewMessage(previousLastID: 50, newestID: 51, mayScroll: false, navigationProtected: false, readingHistory: false), "an inactive conversation followed new messages")
        try composerFocusResumesLatest()
        try historyRestorationRespectsKeyboardIntent()
        try composerWrapUsesOneViewportSnapshot()
        try historyRestorationKeepsTheVisiblePixel()
        try historyPageWaitsForTheWholeGesture()
        print("PASS: incoming and sync messages preserve history; composer focus, explicit sends, bottom gestures, layout and scope isolation")
    }
}
