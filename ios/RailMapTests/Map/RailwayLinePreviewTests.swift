import MapKit
import Testing
@testable import RailMap

@MainActor
struct RailwayLinePreviewTests {
    @Test func osakaLoopUsesItsOwnStationsAndFitsTheWholeLine() async throws {
        let preview = try await RailNetworkStore().linePreview(
            region: .jp, lineID: "jp-西日本旅客鉄道-大阪環状線")
        let codes = preview.stations.map(\.stationCode)
        #expect(codes.count == 19)
        #expect(Set(codes).count == 19)
        let osaka = try #require(codes.firstIndex(of: "007068"))
        #expect(codes.dropFirst(osaka + 1).first == "007091")
        #expect(!preview.bounds.isNull)
        for point in [CLLocationCoordinate2D(latitude: 34.702165, longitude: 135.495878),
                      CLLocationCoordinate2D(latitude: 34.646750, longitude: 135.515620)] {
            #expect(preview.bounds.insetBy(dx: -1, dy: -1).contains(MKMapPoint(point)))
        }
    }

    @Test func rejectsLineFromDifferentPackage() async {
        do {
            _ = try await RailNetworkStore().linePreview(
                region: .jp, lineID: "mo-mlm-taipa")
            Issue.record("The Macao line must not resolve in the Japanese package.")
        } catch {
            #expect(error.localizedDescription.contains("mo-mlm-taipa"))
        }
    }
}
