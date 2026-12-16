import Foundation

// U9 owns this file (CONTRACT §1.1, §2.9; Amendment 1 §2, D-17, F-1, F-2, F-3).
// The label display state machine. Every constant of the lifecycle lives here and nowhere else (D-17):
// the trigger → action table (F-2), the state table (HB ch28 §28.7 W19) and the fade clock (F-1,
// `Label::animate` @ 0x1cae148dc, FADE §5). Time is in seconds (I-23: speed multiplier 1).

public final class LabelAnimator: @unchecked Sendable {
    /// false: action 3 → hide now, 4 → show now (F-1; the engine's animations-off remap 3 → 8, 4 → 5, FADE §9).
    public var animated: Bool

    /// One label's display state (`Label+0x4cc` state, `+0x500` progress, `+0x504` alpha, `+0x4f8` zoom snapshot).
    private struct Entry {
        var state: DisplayState
        var progress: Float      // p ∈ [0, 1]
        var alpha: Float         // eased p
        var fadeOutZoom: Double  // z: styleZoom when state 2 was entered (FADE §4)
    }
    private var entries: [String: Entry] = [:]

    // F-1 constants, EXACT (FADE §3–5): 0.4 s QuadOut in, 0.4 s QuadIn out (styles leave 0x120 / 0x121 unset),
    // progress floor 0.1 / ceiling 0.9 (0x3dcccccd / 0x3f666666), snap thresholds alpha 0.9 / 0.1,
    // zoom-jump cut 0.4 (FADE §5, state 2).
    static let fadeInSeconds: Float = 0.4
    static let fadeOutSeconds: Float = 0.4
    static let progressFloor: Float = 0.1
    static let progressCeiling: Float = 0.9
    static let snapInAlpha: Float = 0.9
    static let snapOutAlpha: Float = 0.1
    static let zoomCut: Double = 0.4

    public init(animated: Bool = true) { self.animated = animated }

    /// EXACT table, HB ch28 §28.7 W19: action 2 → 0,0,0,0; 3 → 0,2,2,2; 4 → 1,1,1,3; 5 → 3,3,3,3; 7 → keep,3,0,keep
    /// (columns = current state 0…3).
    public static func next(_ s: DisplayState, _ a: StateAction) -> DisplayState {
        switch a {
        case .hideNow: return .hidden
        case .hideFade: return s == .hidden ? .hidden : .fadingOut
        case .showFade: return s == .shown ? .shown : .fadingIn
        case .showNow: return .shown
        case .fadeFinished:
            switch s {
            case .fadingIn: return .shown
            case .fadingOut: return .hidden
            case .hidden, .shown: return s
            }
        }
    }

    /// F-2, the one table (EXACT, FADE §6 `Label::layoutForDisplay`): outcome 0x25 → 4; 0x12 / 0x13 → 3; any other
    /// outcome → 2; not staged (0x1e) → 3; zoom band → 3; beyond the band → engine action 8, which acts as 2.
    public static func action(_ t: LabelTrigger) -> StateAction {
        switch t {
        case .placed: return .showFade
        case .bendRejected: return .hideFade
        case .layoutFailed: return .hideNow
        case .unstaged: return .hideFade
        case .zoomBand: return .hideFade
        case .zoomOutside: return .hideNow
        }
    }

    /// Applies each event in order. `zoom` = camera.styleZoom (z), snapshot for the 0.4-zoom cut of a fade-out.
    public func apply(_ events: [(key: String, trigger: LabelTrigger)], zoom: Double) {
        for (key, trigger) in events {
            var a = Self.action(trigger)
            if !animated {   // F-1: the engine's animations-off remap
                if a == .hideFade { a = .hideNow } else if a == .showFade { a = .showNow }
            }
            let old = entries[key] ?? Entry(state: .hidden, progress: 0, alpha: 0, fadeOutZoom: zoom)
            var e = old
            e.state = Self.next(old.state, a)
            switch e.state {
            case .hidden:
                entries[key] = nil                      // entering 0 sets alpha 0; nothing else to keep
                continue
            case .shown:
                e.progress = 1; e.alpha = 1             // entering 3 sets alpha 1
            case .fadingOut:
                if old.state != .fadingOut { e.fadeOutZoom = zoom }   // snapshot only on entry (FADE §4)
            case .fadingIn:
                break                                   // continues from the current p (FADE §9 "collision regain")
            }
            entries[key] = e
        }
    }

    /// One clock step (`Label::animate`, FADE §5). `dt` s (the first tick after idle passes 0); `zoom` = camera.styleZoom.
    /// Returns true while anything animates.
    public func tick(dt: Double, zoom: Double) -> Bool {
        let step = Float(dt)
        var animating = false
        for key in Array(entries.keys) {
            guard var e = entries[key] else { continue }
            switch e.state {
            case .fadingIn:
                e.progress = min(1, max(e.progress, Self.progressFloor) + step / Self.fadeInSeconds)
                e.alpha = e.progress * (2 - e.progress)                       // EaseQuadOut
                if e.progress >= 1 || e.alpha >= Self.snapInAlpha {
                    e.progress = 1; e.alpha = 1; e.state = Self.next(e.state, .fadeFinished)
                }
            case .fadingOut:
                if abs(zoom - e.fadeOutZoom) >= Self.zoomCut {
                    entries[key] = nil                                         // p = a = 0, action 7 → state 0
                    continue
                }
                e.progress = max(0, min(e.progress, Self.progressCeiling) - step / Self.fadeOutSeconds)
                e.alpha = e.progress * e.progress                             // EaseQuadIn
                if e.progress <= 0 || e.alpha <= Self.snapOutAlpha {
                    entries[key] = nil                                         // action 7 → state 0
                    continue
                }
            case .hidden, .shown:
                break
            }
            if e.state == .fadingIn || e.state == .fadingOut { animating = true }
            entries[key] = e
        }
        return animating
    }

    /// 0 when unknown.
    public func alpha(_ key: String) -> Float { entries[key]?.alpha ?? 0 }
    public func state(_ key: String) -> DisplayState { entries[key]?.state ?? .hidden }
    /// Every non-hidden key's state (a snapshot for a label pass staged on another queue, PERF-020).
    public func states() -> [String: DisplayState] { entries.mapValues(\.state) }
}
