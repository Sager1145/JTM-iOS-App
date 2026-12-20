#if DEBUG
import Foundation
import SwiftUI
import Testing
@testable import RailMap

@MainActor
@Suite(.serialized)
struct RailTraceTests {
    @Test func bindingPreservesTransactionAndRedactsContents() throws {
        var text = ""
        var disabled = false
        let binding = Binding<String>(get: { text }, set: { value, transaction in
            text = value
            disabled = transaction.disablesAnimations
        }).railTraced("TextField")
        let start = RailTrace.snapshot()
        let privateValue = UUID().uuidString
        var transaction = Transaction()
        transaction.disablesAnimations = true
        binding.transaction(transaction).wrappedValue = privateValue
        #expect(text == privateValue)
        #expect(disabled)
        let result = RailTrace.snapshot(after: start.latest)
        #expect(result.session == start.session)
        #expect(result.events.contains { $0.kind == "TextField" && $0.file.hasSuffix("RailTraceTests.swift") })
        let json = try JSONEncoder().encode(result)
        #expect(!String(decoding: json, as: UTF8.self).contains(privateValue))
    }

    @Test func ringKeepsOrderedSuffixAndSupportsIncrementalReads() {
        for _ in 0..<2050 { RailTrace.mark("test.rollover") }
        let packet = RailTrace.snapshot()
        #expect(packet.events.count == 2048)
        #expect(packet.discarded >= 2)
        #expect(packet.events.map(\.sequence) == Array((packet.discarded + 1)...packet.latest))
        #expect(RailTrace.snapshot(after: packet.latest).events.isEmpty)
        #expect(RailTrace.snapshot(after: Int.max).events.isEmpty)
        #expect(RailTrace.snapshot(after: packet.latest - 1).events.first?.sequence == packet.latest)
    }
}
#endif
