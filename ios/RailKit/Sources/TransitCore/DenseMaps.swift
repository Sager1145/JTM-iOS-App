import Foundation

// DenseMaps.swift: array-backed replacements for the hash dictionaries of the layout path (Phase 3).
// A link carries 1–8 lines (1.4 on average) and a piece's segments are that link's lines, so a linear scan of a few
// contiguous entries beats hashing, and a table is built by appending in piece order with no buckets and no rehash.
// The three types read like `Dictionary` (subscript, `default:`, iteration as `(key:, value:)`, literals), so the
// equations that use them are unchanged. Iteration order is insertion order (SmallMap), piece order (SegmentTable) and
// key order (IndexMap); nothing may depend on it, as nothing could depend on a dictionary's.

/// Insertion-ordered map with linear lookup, for a handful of keys (the lines of one link, the segments at one node).
public struct SmallMap<Key: Equatable, Value>: Sequence, ExpressibleByDictionaryLiteral {
    public typealias Element = (key: Key, value: Value)
    @usableFromInline var items: ContiguousArray<Element>

    @inlinable public init() { items = [] }
    public init(dictionaryLiteral elements: (Key, Value)...) {
        items = []
        items.reserveCapacity(elements.count)
        for (k, v) in elements { self[k] = v }
    }
    public init<S: Sequence>(uniqueKeysWithValues s: S) where S.Element == (Key, Value) {
        items = []
        for (k, v) in s { self[k] = v }
    }
    public init(_ d: [Key: Value]) where Key: Hashable {
        items = []
        items.reserveCapacity(d.count)
        for (k, v) in d { items.append((k, v)) }
    }

    @inlinable func index(_ key: Key) -> Int? {
        var i = 0
        while i < items.count {
            if items[i].key == key { return i }
            i += 1
        }
        return nil
    }
    @inlinable public subscript(key: Key) -> Value? {
        get { index(key).map { items[$0].value } }
        set {
            if let i = index(key) {
                if let v = newValue { items[i].value = v } else { items.remove(at: i) }
            } else if let v = newValue {
                items.append((key, v))
            }
        }
    }
    @inlinable public subscript(key: Key, default d: @autoclosure () -> Value) -> Value {
        get { index(key).map { items[$0].value } ?? d() }
        _modify {
            let i: Int
            if let found = index(key) { i = found } else { i = items.count; items.append((key, d())) }
            yield &items[i].value
        }
    }
    @inlinable public var count: Int { items.count }
    @inlinable public var isEmpty: Bool { items.isEmpty }
    public var keys: [Key] { items.map(\.key) }
    public var values: [Value] { items.map(\.value) }
    public mutating func reserveCapacity(_ n: Int) { items.reserveCapacity(n) }
    public func mapValues<T>(_ f: (Value) throws -> T) rethrows -> SmallMap<Key, T> {
        var out = SmallMap<Key, T>()
        out.items.reserveCapacity(items.count)
        for e in items { out.items.append((e.key, try f(e.value))) }
        return out
    }
    public func makeIterator() -> IndexingIterator<ContiguousArray<Element>> { items.makeIterator() }
}

extension SmallMap: Sendable where Key: Sendable, Value: Sendable {}
extension SmallMap: Equatable where Value: Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        a.count == b.count && a.items.allSatisfy { b[$0.key] == $0.value }
    }
}

/// The lines of one link.
public typealias LineMap<Value> = SmallMap<LineIndex, Value>

/// Values per segment (piece, line), stored flat in piece order: `base[p] ..< base[p + 1]` are the entries of piece p.
/// Built by assigning keys in ascending piece order (an append); any other order still works (an insertion).
public struct SegmentTable<Value>: Sequence, ExpressibleByDictionaryLiteral {
    public typealias Element = (key: SegmentKey, value: Value)
    @usableFromInline var base: [Int32] = [0]          // pieces + 1 entries
    @usableFromInline var lines: [Int32] = []
    @usableFromInline var vals: [Value] = []

    @inlinable public init() {}
    public init(dictionaryLiteral elements: (SegmentKey, Value)...) { for (k, v) in elements { self[k] = v } }
    public init(_ d: [SegmentKey: Value]) {
        for (k, v) in d.sorted(by: { ($0.key.piece, $0.key.line) < ($1.key.piece, $1.key.line) }) { self[k] = v }
    }
    public mutating func reserveCapacity(pieces: Int, segments: Int) {
        base.reserveCapacity(pieces + 1); lines.reserveCapacity(segments); vals.reserveCapacity(segments)
    }

    @inlinable func slot(_ key: SegmentKey) -> Int? {
        let p = key.piece
        guard p >= 0, p + 1 < base.count else { return nil }
        let l = Int32(truncatingIfNeeded: key.line)
        var i = Int(base[p])
        let e = Int(base[p + 1])
        while i < e { if lines[i] == l { return i }; i += 1 }
        return nil
    }
    @inlinable public subscript(key: SegmentKey) -> Value? {
        get { slot(key).map { vals[$0] } }
        set {
            if let i = slot(key) {
                if let v = newValue { vals[i] = v; return }
                lines.remove(at: i); vals.remove(at: i)
                for q in (key.piece + 1)..<base.count { base[q] -= 1 }
                return
            }
            guard let v = newValue else { return }
            precondition(key.piece >= 0, "negative piece index")
            while base.count < key.piece + 2 { base.append(Int32(lines.count)) }
            let at = Int(base[key.piece + 1])
            if at == lines.count {
                lines.append(Int32(truncatingIfNeeded: key.line)); vals.append(v)
            } else {
                lines.insert(Int32(truncatingIfNeeded: key.line), at: at); vals.insert(v, at: at)
            }
            for q in (key.piece + 1)..<base.count { base[q] += 1 }
        }
    }
    @inlinable public var count: Int { vals.count }
    @inlinable public var isEmpty: Bool { vals.isEmpty }
    /// Pieces the table has rows for (some may be empty).
    @inlinable public var pieceCount: Int { base.count - 1 }
    /// Entries of one piece, as slot indices into `line(at:)` / `value(at:)`.
    @inlinable public func slots(ofPiece p: PieceIndex) -> Range<Int> {
        p >= 0 && p + 1 < base.count ? Int(base[p])..<Int(base[p + 1]) : 0..<0
    }
    @inlinable public func line(at slot: Int) -> LineIndex { LineIndex(lines[slot]) }
    @inlinable public func value(at slot: Int) -> Value { vals[slot] }
    /// Appends every entry of `piece` in `other` as the entries of `newPiece`, which must be ≥ every piece stored.
    public mutating func appendPiece(_ newPiece: PieceIndex, from other: SegmentTable<Value>, piece: PieceIndex) {
        precondition(newPiece + 1 >= base.count, "appendPiece out of order")
        while base.count < newPiece + 2 { base.append(Int32(lines.count)) }
        let r = other.slots(ofPiece: piece)
        lines.append(contentsOf: other.lines[r]); vals.append(contentsOf: other.vals[r])
        base[newPiece + 1] = Int32(lines.count)
    }
    public var keys: [SegmentKey] { map(\.key) }
    public var values: [Value] { vals }

    public struct Iterator: IteratorProtocol {
        @usableFromInline let table: SegmentTable<Value>
        @usableFromInline var piece = 0, slot = 0
        @inlinable init(_ t: SegmentTable<Value>) { table = t }
        @inlinable public mutating func next() -> Element? {
            guard slot < table.vals.count else { return nil }
            while Int(table.base[piece + 1]) <= slot { piece += 1 }
            defer { slot += 1 }
            return (SegmentKey(piece: piece, line: LineIndex(table.lines[slot])), table.vals[slot])
        }
    }
    @inlinable public func makeIterator() -> Iterator { Iterator(self) }
}

extension SegmentTable: Sendable where Value: Sendable {}
extension SegmentTable: Equatable where Value: Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        a.count == b.count && a.allSatisfy { b[$0.key] == $0.value }
    }
}

/// Values per dense index (node), nil where nothing was stored.
public struct IndexMap<Value>: Sequence, ExpressibleByDictionaryLiteral {
    public typealias Element = (key: Int, value: Value)
    @usableFromInline var slots: [Value?] = []
    @usableFromInline var stored = 0

    @inlinable public init() {}
    public init(count: Int) { slots = Array(repeating: nil, count: count) }
    public init(dictionaryLiteral elements: (Int, Value)...) { for (k, v) in elements { self[k] = v } }

    @inlinable public subscript(key: Int) -> Value? {
        get { key >= 0 && key < slots.count ? slots[key] : nil }
        set {
            precondition(key >= 0, "negative index")
            if key >= slots.count {
                guard newValue != nil else { return }
                slots.append(contentsOf: repeatElement(nil, count: key + 1 - slots.count))
            }
            stored += (newValue == nil ? 0 : 1) - (slots[key] == nil ? 0 : 1)
            slots[key] = newValue
        }
    }
    @inlinable public subscript(key: Int, default d: @autoclosure () -> Value) -> Value {
        get { self[key] ?? d() }
        _modify {
            if self[key] == nil { self[key] = d() }
            var v = slots[key]!
            slots[key] = nil                       // unique while modified
            defer { slots[key] = v }
            yield &v
        }
    }
    @inlinable public var count: Int { stored }
    @inlinable public var isEmpty: Bool { stored == 0 }
    public var keys: [Int] { slots.indices.filter { slots[$0] != nil } }
    public var values: [Value] { slots.compactMap { $0 } }
    public func makeIterator() -> AnyIterator<Element> {
        var i = 0
        let s = slots
        return AnyIterator {
            while i < s.count {
                defer { i += 1 }
                if let v = s[i] { return (i, v) }
            }
            return nil
        }
    }
}

extension IndexMap: Sendable where Value: Sendable {}
extension IndexMap: Equatable where Value: Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        a.count == b.count && a.allSatisfy { b[$0.key] == $0.value }
    }
}
