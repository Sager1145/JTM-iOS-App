import Testing

@testable import RailCore

struct CompanyPartsTests {
    @Test func throughServiceCompaniesSplitOnEitherSlash() {
        let registry = RegistryBundle(
            region: "jp", run: 1, stationCodes: [:], groupCodes: [:],
            operators: ["op:jp:1": ["JR東日本"], "op:jp:2": ["東武"],
                        "op:jp:3": ["東急"], "op:jp:4": ["東京メトロ"]], stationOperator: [:])
        func operators(_ company: String) -> [String]? {
            let train = Train(id: "ride", number: "1", company: company,
                              origin: "A", destination: "B", stops: [], region: "jp")
            return RegistryIdentityUpgrade.apply(train, bundle: registry).operatorIDs
        }
        #expect(operators("JR東日本／東武") == ["op:jp:1", "op:jp:2"])
        #expect(operators("JR東日本/東武") == ["op:jp:1", "op:jp:2"])
        #expect(operators(" 東急 ／／ 東京メトロ ") == ["op:jp:3", "op:jp:4"])
    }
}
