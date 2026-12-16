import Foundation

// RailMerge.swift (U6, CONTRACT §1.1, §2.7 step 1; Amendment 1 B-1…B-4).
// The three MergeGroup passes of `TransitTileData::updateLineStyles` (0x1cb54b73c–0x1cb54c328, EXACT), run per link
// over the link's present records in stored relation order. The merge system key is `MergeLineInputs.system`
// (the tile system record, B-1); the pass-1 colour key is `colorKey` (B-3).

extension MergeGrouping {
    /// Three passes (HB ch26 §26.3, B-2 EXACT); members in `order`.
    /// Pass 1 (unless mask ∋ 1): visible members whose own `0x109` is set, keyed by (system, rgba); merges at |g| ≥ 2 → type 1.
    /// Pass 2 (unless mask ∋ 2): members still visible after pass 1 (not hidden), keyed by system; merges at
    /// |g| > rep's `0x10b` → type 2.
    /// Pass 3 (unless mask ∋ 4): members still visible after passes 1–2 whose own `0x10c` is set and attr 53 ≠ −1, keyed
    /// by attr 53; merges at |g| > rep's `0x10d` → type 3.
    /// `rep` = first selected member in `order`, else the first member. Every member gets the pass's type and
    /// `hidden = (m ≠ rep)`. A member hidden earlier follows its representative (the chain end is `representative`)
    /// and keeps its earlier type. Not visible: `hidden`, type 0, `representative = nil` (B-4).
    public static func compute(order: [LineIndex], inputs: (LineIndex) -> MergeLineInputs,
                               disable: MergeDisableMask) -> LineMap<SegmentMergeState> {
        // One record (most links): no pass 1 (needs two members); passes 2 and 3 are groups of one, which merge when
        // the threshold is below 1 and leave the line its own representative.
        if order.count == 1 {
            let l = order[0], i = inputs(l)
            guard i.visible else { return [l: SegmentMergeState(mergeType: 0, hidden: true, representative: nil)] }
            var type: UInt8 = 0
            if !i.separateLane, !disable.contains(.sysThresh), 1 > i.sysThresh { type = 2 }
            if !i.separateLane, !disable.contains(.group), i.group, i.group53 != -1, 1 > i.groupThresh { type = 3 }
            return [l: SegmentMergeState(mergeType: type, hidden: false, representative: l)]
        }
        var input = LineMap<MergeLineInputs>()
        for l in order where input[l] == nil { input[l] = inputs(l) }
        var mergeType = LineMap<UInt8>()
        var hidden = LineMap<Bool>()
        var groupRep = LineMap<LineIndex>()           // direct representative of the pass that hid the member
        for l in order {
            let v = input[l]!.visible
            mergeType[l] = 0
            hidden[l] = !v
        }

        /// Groups of `members` by `key` in first-appearance order; members keep `order` order inside a group.
        func groups<K: Equatable>(_ members: [LineIndex], key: (LineIndex) -> K) -> [[LineIndex]] {
            var index = SmallMap<MergeKey<K>, Int>()
            var out: [[LineIndex]] = []
            for m in members {
                let k = MergeKey(value: key(m), isShinkansen: input[m]!.isShinkansen)
                if let i = index[k] { out[i].append(m) } else { index[k] = out.count; out.append([m]) }
            }
            return out
        }
        func representative(_ g: [LineIndex]) -> LineIndex { g.first { input[$0]!.selected } ?? g[0] }
        func merge(_ g: [LineIndex], type t: UInt8) {
            let rep = representative(g)
            for m in g {
                mergeType[m] = t
                hidden[m] = (m != rep)
                if m != rep { groupRep[m] = rep }
            }
        }

        let visible = order.filter { input[$0]!.visible }
        if !disable.contains(.sameSysColor) {
            let members = visible.filter { input[$0]!.sameSysColor && !input[$0]!.separateLane }
            for g in groups(members, key: { SystemColor(system: input[$0]!.system, rgba: input[$0]!.rgba) }) where g.count >= 2 {
                merge(g, type: 1)
            }
        }
        if !disable.contains(.sysThresh) {
            let members = visible.filter { !hidden[$0]! && !input[$0]!.separateLane }
            for g in groups(members, key: { input[$0]!.system }) where UInt32(g.count) > input[representative(g)]!.sysThresh {
                merge(g, type: 2)
            }
        }
        if !disable.contains(.group) {
            let members = visible.filter { !hidden[$0]! && input[$0]!.group && input[$0]!.group53 != -1 && !input[$0]!.separateLane }
            for g in groups(members, key: { input[$0]!.group53 }) where UInt32(g.count) > input[representative(g)]!.groupThresh {
                merge(g, type: 3)
            }
        }

        var out = LineMap<SegmentMergeState>()
        for l in order {
            guard input[l]!.visible else {
                out[l] = SegmentMergeState(mergeType: 0, hidden: true, representative: nil)
                continue
            }
            var r = l
            while let next = groupRep[r] { r = next }   // chained group pointers (B-2); only hidden members have one
            out[l] = SegmentMergeState(mergeType: mergeType[l]!, hidden: hidden[l]!, representative: r)
        }
        return out
    }

    /// Pass-1 colour key (B-3, EXACT): RGBA8 of the line's linear colour (`ColorSpace.linearBytes`).
    public static func colorKey(_ tile: RGBA8) -> RGBA8 {
        ColorSpace.linearBytes(tile)
    }
}

/// Pass-1 key (system record, colour key).
private struct SystemColor: Hashable {
    var system: Int
    var rgba: RGBA8
}

/// Apply the original colour, system and group thresholds independently within
/// each railway class. Services sharing a Shinkansen trunk still merge normally.
private struct MergeKey<Value: Equatable>: Equatable {
    var value: Value
    var isShinkansen: Bool
}
