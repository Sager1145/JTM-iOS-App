import Foundation
import Testing
@testable import RailCore

struct SourceNodeGraphTests {
    @Test("Source IDs decode intact and malformed explicit tables fail instead of coordinate fallback")
    func decoding() throws {
        func decode(_ ids: Any) throws -> RouteGraph.SectionFeature {
            let payload: [String: Any] = ["properties": ["operator": "Operator", "line_name": "Rail", "source_node_ids": ids],
                "geometry": ["type": "LineString", "coordinates": [[139.0,35.0],[139.001,35.0]]]]
            return try JSONDecoder().decode(RouteGraph.SectionFeature.self,
                from: JSONSerialization.data(withJSONObject: payload))
        }
        #expect(try decode([["a", "b"]]).sourceNodeIDs == [["a", "b"]])
        let malformed: [Any] = [NSNull(), [], [["a"]], [["", "b"]], [[1, 2]], ["not-a-line"], [["a", "b"], ["extra"]]]
        for ids in malformed {
            #expect(throws: (any Error).self) { try decode(ids) }
        }
    }
}
