import Foundation
import Testing

@testable import RailCore

struct EditorCatalogTests {

    @Test func exactNameIndexDeduplicatesAliasesWithoutMergingStations() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("1", operatorName: "East", stations: [
                station("B", name: "ＡＢＣ", nameRoma: "abc"), station("A", name: "中央", nameRoma: "ABC")]),
            sourceLine("2", region: "tw", stations: [station("A", name: "Abc")])
        ])
        let all = catalog.candidates(named: " abc ", regionCode: nil)
        #expect(all.map { $0.key.regionCode + $0.key.sourceCode } == ["jpA", "jpB", "twA"])
        #expect(catalog.candidates(named: "ＡＢＣ", regionCode: "jp").map(\.key.sourceCode) == ["A", "B"])
        #expect(catalog.operatorNames(in: "jp")["jp|East"] == "East")
        #expect(catalog.candidates(named: "ABC", regionCode: "hk").isEmpty)
    }

    @Test func combinedStationAndLine() {
        let interchange = station("S1", name: "品川", nameRoma: "Shinagawa")
        let catalog = EditorCatalogBuilder.build([
            sourceLine("fast", name: "東海道新幹線", nameRoma: "Tokaido Shinkansen", operatorName: "JR Central",
                       stations: [interchange, station("S2", name: "京都")]),
            sourceLine("loop", name: "山手線", operatorName: "JR East", stations: [interchange])
        ])
        let index = catalog.stationSearchIndex(regionCode: "jp")
        for query in ["東海道新幹線 品川", "品川 東海道新幹線", "Tokaido Shinkansen Shinagawa"] {
            let result = index.search(StationSearchQuery(regionCode: "jp", needle: query, eligibility: .current))
            #expect(result.lines.map(\.id) == ["fast"], "\(query)")
            #expect(result.lines.flatMap(\.hits).map(\.currentCode) == ["S1"], "\(query)")
        }
    }

    @Test func sameDisplayNameWithDifferentLineIDsStaysTwoLines() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "本線", operatorName: "JR East"),
            sourceLine("line-b", name: "本線", operatorName: "Tokyo Metro"),
        ])

        #expect(catalog.line(id: "line-a", regionCode: "jp")?.name == "本線")
        #expect(catalog.line(id: "line-b", regionCode: "jp")?.name == "本線")
        #expect(catalog.operators(in: "jp").map(\.id) == ["jp|JR East", "jp|Tokyo Metro"])
        let east = catalog.lines(operatorID: "jp|JR East").map(\.id)
        let metro = catalog.lines(operatorID: "jp|Tokyo Metro").map(\.id)
        #expect(east == ["line-a"])
        #expect(metro == ["line-b"])
        #expect(east.allSatisfy { !metro.contains($0) })
    }

    @Test func linesInRegionReturnsBothLinesThatShareADisplayName() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-b", name: "本線", operatorName: "Tokyo Metro"),
            sourceLine("line-a", name: "本線", operatorName: "JR East"),
            sourceLine("other", region: "tw", name: "本線", operatorName: "Metro"),
        ])

        let lines = catalog.lines(in: "jp")
        #expect(lines.map(\.id) == ["line-a", "line-b"])
        #expect(lines.map(\.name) == ["本線", "本線"])
    }

    @Test func linesInRegionOrdersByNameThenID() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("z-line", name: "山手線", operatorName: "JR East"),
            sourceLine("a-line", name: "中央線", operatorName: "JR East"),
            sourceLine("m-line", name: "中央線", operatorName: "Tokyo Metro"),
        ])

        #expect(catalog.lines(in: "jp").map(\.id) == ["a-line", "m-line", "z-line"])
        #expect(catalog.stations(in: "jp").isEmpty)
    }

    @Test func oneStationOnTwoLinesKeepsArrayOrder() {
        let sharedOnLaterLine = station("S1", name: "中央", longitude: 10, latitude: 1)
        let sharedOnEarlierID = station("S1", name: "中央駅", nameRoma: "Chuo", longitude: 20, latitude: 2)
        let catalog = EditorCatalogBuilder.build([
            sourceLine("m-line", operatorName: "JR East", stations: [sharedOnLaterLine]),
            sourceLine(
                "a-line", operatorName: "Metro",
                stations: [
                    station("E", name: "東", longitude: 140, latitude: 35),
                    station("W", name: "西", longitude: 130, latitude: 36),
                    sharedOnEarlierID,
                ]),
        ])

        let key = StationKey(regionCode: "jp", sourceCode: "S1")
        #expect(catalog.memberships(stationKey: key).map(\.lineID) == ["a-line", "m-line"])
        #expect(catalog.memberships(stationKey: key).map(\.membershipID) == [
            "jp|a-line|S1|2", "jp|m-line|S1|0",
        ])
        #expect(catalog.station(key)?.longitude == 20)
        #expect(catalog.station(key)?.latitude == 2)
        #expect(catalog.station(key)?.aliases == ["Chuo"])

        let along = catalog.memberships(lineID: "a-line", regionCode: "jp")
        #expect(along.map(\.sequence) == [0, 1, 2])
        #expect(along.map(\.longitude) == [140, 130, 20])
        #expect(along.map(\.stationKey.sourceCode) == ["E", "W", "S1"])
        #expect(catalog.memberships(lineID: "m-line", regionCode: "jp").map(\.sequence) == [0])
    }

    @Test func sameSourceCodeInTwoRegionsIsTwoStations() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("yamanote", region: "jp", operatorName: "JR East", stations: [
                station("S1", name: "Central", nameRoma: "Sentoraru"),
            ]),
            sourceLine("red", region: "tw", operatorName: "Metro", stations: [
                station("S1", name: "Central"),
            ]),
        ])

        let japan = StationKey(regionCode: "jp", sourceCode: "S1")
        let taiwan = StationKey(regionCode: "tw", sourceCode: "S1")
        #expect(japan != taiwan)
        #expect(catalog.station(japan)?.key.sourceCode == "S1")
        #expect(catalog.station(taiwan)?.key.sourceCode == "S1")

        let both = catalog.candidates(named: "  central ", regionCode: nil)
        #expect(both.map(\.key) == [japan, taiwan])
        #expect(catalog.candidates(named: "Central", regionCode: "jp").map(\.key) == [japan])
        #expect(catalog.candidates(named: "Sentoraru", regionCode: nil).map(\.key) == [japan])
        #expect(catalog.candidates(named: "Central", regionCode: "tw").map(\.key) == [taiwan])
    }

    @Test func indexesHaveNoDanglingReferencesAndBuildIsStable() {
        let sources = [
            sourceLine("line-a", name: "本線", nameNorm: "本", nameRoma: "Main", operatorName: "JR East", operatorShort: "JR", stations: [
                station("S1", name: "東京", nameRoma: "Tokyo", longitude: 139.7, latitude: 35.7),
                station("S2", name: "品川", longitude: 139.7, latitude: 35.6),
            ]),
            sourceLine("line-b", name: "南北線", operatorName: "Tokyo Metro", stations: [
                station("S1", name: "東京", longitude: 139.8, latitude: 35.7),
            ]),
            sourceLine("red", region: "tw", operatorName: "Metro", stations: [
                station("S9", name: "Union", longitude: 121.0, latitude: 25.0),
            ]),
        ]
        let catalog = EditorCatalogBuilder.build(sources)
        let again = EditorCatalogBuilder.build(sources)

        #expect(catalog.issues.isEmpty)
        #expect(!catalog.issues.contains(.dangling))
        let regions = ["jp", "tw"]
        #expect(identity(catalog, regions: regions) == identity(again, regions: regions))

        var membershipIDs: [String] = []
        for region in regions {
            for op in catalog.operators(in: region) {
                for line in catalog.lines(operatorID: op.id) where line.regionCode == region {
                    #expect(catalog.line(id: line.id, regionCode: region) != nil)
                    for membership in catalog.memberships(lineID: line.id, regionCode: region) {
                        #expect(catalog.station(membership.stationKey) != nil)
                        #expect(catalog.line(id: membership.lineID, regionCode: membership.regionCode) != nil)
                        #expect(membership.regionCode == region)
                        membershipIDs.append(membership.membershipID)
                        for back in catalog.memberships(stationKey: membership.stationKey) {
                            #expect(catalog.line(id: back.lineID, regionCode: back.regionCode) != nil)
                            #expect(catalog.station(back.stationKey) != nil)
                        }
                    }
                }
            }
        }
        #expect(Set(membershipIDs).count == membershipIDs.count)
        #expect(catalog.line(id: "line-a", regionCode: "jp")?.aliases == ["Main", "本"])
    }

    @Test func operatorShortIsAnAliasNotAnotherOperator() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", operatorName: "JR East", operatorShort: "JR"),
            sourceLine("line-b", operatorName: "JR East", operatorShort: "JR East"),
        ])

        #expect(catalog.operators(in: "jp").map(\.id) == ["jp|JR East"])
        #expect(catalog.operators(in: "jp").first?.shortName == "JR")
        #expect(catalog.operators(in: "jp").first?.aliases == ["JR"])
        #expect(catalog.lines(operatorID: "jp|JR East").map(\.id) == ["line-a", "line-b"])
        #expect(catalog.lines(operatorID: "jp|JR").isEmpty)
    }

    @Test func whitespaceInTheOfficialNameIsOneOperator() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", operatorName: "JR  East"),
            sourceLine("line-b", operatorName: " JR East "),
        ])
        #expect(catalog.operators(in: "jp").map(\.id) == ["jp|JR East"])
        #expect(catalog.lines(operatorID: "jp|JR East").map(\.id) == ["line-a", "line-b"])
    }

    @Test func redirectReplacesTheSynthesizedOperatorID() {
        let catalog = EditorCatalogBuilder.build(
            [sourceLine("line-a", operatorName: "Old Co", stations: [station("S1", name: "A")])],
            operatorRedirects: [
                OperatorRedirect(regionCode: "jp", fromOfficialName: "Old Co", operatorID: "jp|New Co"),
            ]
        )
        #expect(catalog.issues.isEmpty)
        #expect(catalog.line(id: "line-a", regionCode: "jp")?.operatorIDs == ["jp|New Co"])
        #expect(catalog.lines(operatorID: "jp|New Co").map(\.id) == ["line-a"])
        #expect(catalog.lines(operatorID: "jp|Old Co").isEmpty)
        #expect(catalog.operators(in: "jp").map(\.id) == ["jp|New Co"])
    }

    @Test func redirectChainUsesTheGivenIDWhenItTerminates() {
        let catalog = EditorCatalogBuilder.build(
            [sourceLine("line-a", operatorName: "A")],
            operatorRedirects: [
                OperatorRedirect(regionCode: "jp", fromOfficialName: "A", operatorID: "jp|B"),
                OperatorRedirect(regionCode: "jp", fromOfficialName: "B", operatorID: "jp|Real Co"),
            ]
        )
        #expect(catalog.issues.isEmpty)
        #expect(catalog.line(id: "line-a", regionCode: "jp")?.operatorIDs == ["jp|B"])
    }

    @Test func cyclicRedirectFallsBackToTheSynthesizedID() {
        let catalog = EditorCatalogBuilder.build(
            [sourceLine("line-a", operatorName: "A", stations: [station("S1", name: "駅")])],
            operatorRedirects: [
                OperatorRedirect(regionCode: "jp", fromOfficialName: "A", operatorID: "jp|B"),
                OperatorRedirect(regionCode: "jp", fromOfficialName: "B", operatorID: "jp|A"),
            ]
        )
        #expect(catalog.issues.contains(.redirectCycle(regionCode: "jp", fromOfficialName: "A")))
        #expect(catalog.issues.contains(.redirectCycle(regionCode: "jp", fromOfficialName: "B")))
        #expect(catalog.line(id: "line-a", regionCode: "jp")?.operatorIDs == ["jp|A"])
        #expect(catalog.operators(in: "jp").map(\.id) == ["jp|A"])
    }

    @Test func blankOperatorsDoNotMergeAcrossLines() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", operatorName: nil, stations: [station("S1", name: "A")]),
            sourceLine("line-b", operatorName: "   ", stations: [station("S2", name: "B")]),
        ])
        #expect(Set(catalog.operators(in: "jp").map(\.id)) == [
            "jp|__line__|line-a", "jp|__line__|line-b",
        ])
        #expect(catalog.lines(operatorID: "jp|__line__|line-a").map(\.id) == ["line-a"])
        #expect(catalog.lines(operatorID: "jp|__line__|line-b").map(\.id) == ["line-b"])
    }

    @Test func duplicateLineIDKeepsTheFirstStationList() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", operatorName: "A", stations: [station("S1", name: "Kept")]),
            sourceLine("line-a", operatorName: "B", stations: [station("S2", name: "Dropped")]),
        ])
        #expect(catalog.issues.contains(.duplicateLineID(regionCode: "jp", lineID: "line-a")))
        #expect(catalog.station(StationKey(regionCode: "jp", sourceCode: "S1"))?.name == "Kept")
        #expect(catalog.station(StationKey(regionCode: "jp", sourceCode: "S2")) == nil)
        #expect(catalog.line(id: "line-a", regionCode: "jp")?.operatorIDs == ["jp|A"])
        #expect(catalog.lines(operatorID: "jp|B").isEmpty)
    }

    @Test func packageSourcesDoNotNeedSegments() throws {
        let json = Data(
            """
            {"format":"compact-v1","version":"1","country":"jp","lines":[
              {"id":"yamanote","name":"山手線","rank":1,"operator":"JR East",
               "stations":[["S1","東京",139.7,35.6,"Tokyo"]],"segments":[]}
            ]}
            """.utf8)
        let package = try JSONDecoder().decode(CompactPackage.self, from: json)
        let sources = EditorCatalogBuilder.sources(regionCode: "jp", package: package)
        #expect(sources.count == 1)
        #expect(sources[0].stations.map(\.sourceCode) == ["S1"])
        #expect(sources[0].stations.map(\.longitude) == [139.7])

        let catalog = EditorCatalogBuilder.build(sources)
        let key = StationKey(regionCode: "jp", sourceCode: "S1")
        #expect(catalog.station(key)?.name == "東京")
        #expect(catalog.memberships(lineID: "yamanote", regionCode: "jp").map(\.sequence) == [0])
    }

    @Test func stationDirectoryIndexesLinesThatOmitSegments() throws {
        let json = Data(
            """
            {"format":"compact-v1","version":"1","country":"jp","lines":[
              {"id":"yamanote","name":"山手線","nameNorm":"山手","nameRoma":"Yamanote",
               "operator":"JR East","operatorShort":"JR",
               "stations":[["S1","東京",139.7,35.6,"Tokyo"]]}
            ]}
            """.utf8)
        let directory = try JSONDecoder().decode(CompactPackage.StationDirectory.self, from: json)
        let sources = directory.lineSources()
        #expect(sources.map(\.regionCode) == ["jp"])
        #expect(sources[0].nameNorm == "山手")
        #expect(sources[0].stations.map(\.sourceCode) == ["S1"])

        let catalog = EditorCatalogBuilder.build(sources)
        let key = StationKey(regionCode: "jp", sourceCode: "S1")
        #expect(catalog.station(key)?.name == "東京")
        #expect(catalog.station(key)?.aliases == ["Tokyo"])
        #expect(catalog.station(key)?.longitude == 139.7)
        #expect(catalog.line(id: "yamanote", regionCode: "jp")?.aliases == ["Yamanote", "山手"])
        #expect(catalog.operators(in: "jp").map(\.id) == ["jp|JR East"])
        #expect(catalog.memberships(lineID: "yamanote", regionCode: "jp").map(\.membershipID) == [
            "jp|yamanote|S1|0",
        ])
    }

    @Test func sameDisplayNameStaysTwoStationIdentities() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "東北本線", operatorName: "JR East", stations: [
                station("S1", name: "大宮", longitude: 139.6, latitude: 35.9),
            ]),
            sourceLine("line-b", name: "東海道本線", operatorName: "JR West", stations: [
                station("S2", name: "大宮", longitude: 135.5, latitude: 35.0),
            ]),
        ])
        let result = catalog.searchStations(StationSearchQuery(
            regionCode: "jp", needle: "大宮", eligibility: .current))
        let codes = result.suggestions.map(\.currentCode)
        #expect(codes == ["S1", "S2"])
        #expect(Set(result.lines.flatMap(\.hits).map(\.currentCode)) == ["S1", "S2"])
    }

    @Test func candidateNamesFoldFullwidthCompatibilityForms() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "山手線", operatorName: "JR East", stations: [
                station("S1", name: "Shinjuku", longitude: 139.7, latitude: 35.7),
            ]),
        ])
        #expect(catalog.candidates(named: "ｓｈｉｎｊｕｋｕ", regionCode: "jp").map(\.key.sourceCode) == ["S1"])
    }

    @Test func exactStationOutranksEarlierPrefixesBeforeLimitingSectionsAndRows() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "A", operatorName: "A", stations: [
                station("S1", name: "Shinagawa East", longitude: 139.7, latitude: 35.7),
            ]),
            sourceLine("line-z", name: "Z", operatorName: "Z", stations: [
                station("S2", name: "Shinagawa West", longitude: 139.7, latitude: 35.7),
                station("S3", name: "Shinagawa", longitude: 139.7, latitude: 35.7),
            ]),
        ])
        let result = catalog.searchStations(StationSearchQuery(
            regionCode: "jp", needle: "shinagawa", eligibility: .current, sectionLimit: 1, rowLimit: 1))
        #expect(result.lines.first?.hits.first?.currentCode == "S3")
        #expect(result.suggestions.first?.currentCode == "S3")
    }

    @Test func literalStationOnNamedLineWinsOverOperator() {
        let shared = station("S1", name: "広島", longitude: 132.47, latitude: 34.4)
        let catalog = EditorCatalogBuilder.build([
            sourceLine("hsr", name: "山陽新幹線", operatorName: "JR West", stations: [shared]),
            sourceLine("tram", name: "本線", operatorName: "広島電鉄", stations: [shared]),
        ])
        for query in ["山陽新幹線 広島", "広島 山陽新幹線"] {
            let result = catalog.searchStations(StationSearchQuery(regionCode: "jp", needle: query, eligibility: .current))
            #expect(result.lines.map(\.id) == ["hsr"])
            #expect(result.suggestions.map(\.currentCode) == ["S1"])
            #expect(result.response?.parsed.applied.isEmpty == true)
        }
    }

    @Test func oneStationOnTwoLinesIsOneSuggestion() {
        let shared = station("S1", name: "中央", longitude: 139.7, latitude: 35.7)
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "山手線", operatorName: "JR East", stations: [shared]),
            sourceLine("line-b", name: "中央線", operatorName: "JR East", stations: [shared]),
        ])
        let result = catalog.searchStations(StationSearchQuery(
            regionCode: "jp", needle: "中央", eligibility: .current))
        #expect(result.suggestions.map(\.currentCode) == ["S1"])
        #expect(result.lines.map(\.id).sorted() == ["line-a", "line-b"])
    }

    @Test func retiredStationStaysDistinctAndRequiresAnOpenDate() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "東北本線", operatorName: "JR East", stations: [
                station("S1", name: "大宮", longitude: 139.6, latitude: 35.9),
            ]),
        ])
        let retired = RetiredStation(
            id: "history:omiya",
            name: "大宮",
            lineName: "東北本線",
            operatorName: "JR East",
            longitude: 139.6,
            latitude: 35.9,
            periods: [RetiredStation.Period(validFrom: "1900-01-01", validTo: "1980-01-01")],
            certifiedCode: nil)
        let open = catalog.searchStations(StationSearchQuery(
            regionCode: "jp", needle: "大宮", rideDate: "1970-06-01",
            eligibility: [.current, .retired]), retired: [retired])
        #expect(open.suggestions.map(\.currentCode) == ["S1"])
        #expect(open.retired.map(\.retiredID) == ["history:omiya"])

        let closed = catalog.searchStations(StationSearchQuery(
            regionCode: "jp", needle: "大宮", rideDate: "2024-01-01",
            eligibility: [.current, .retired]), retired: [retired])
        #expect(closed.retired.isEmpty)
        #expect(closed.suggestions.map(\.currentCode) == ["S1"])

        let undated = catalog.searchStations(StationSearchQuery(
            regionCode: "jp", needle: "大宮", rideDate: nil,
            eligibility: .retired), retired: [retired])
        #expect(undated.retired.isEmpty)
        #expect(undated.suggestions.isEmpty)
    }

    @Test func retiredLineFilterKeepsTheOpenSetWhenCatalogNamesDoNotMatch() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "山手線", operatorName: "JR East", stations: [
                station("S1", name: "東京", longitude: 139.7, latitude: 35.7),
            ]),
        ])
        let retired = RetiredStation(
            id: "history:rumoi",
            name: "留萌",
            lineName: "留萌本線",
            operatorName: "JR",
            longitude: 141.6,
            latitude: 43.9,
            periods: [RetiredStation.Period(validFrom: "1910-01-01", validTo: "2023-04-01")],
            certifiedCode: nil)
        let index = catalog.stationSearchIndex(regionCode: "jp")
        let unmatched = index.eligibleRetired([retired], rideDate: "2000-01-01", lineIDs: ["line-a"])
        #expect(unmatched.map(\.id) == ["history:rumoi"])
        let dated = index.search(StationSearchQuery(
            regionCode: "jp", needle: "留萌", rideDate: "2000-01-01",
            eligibility: .retired, lineIDs: ["line-a"]), retired: [retired])
        #expect(dated.retired.map(\.retiredID) == ["history:rumoi"])
        let currentOnly = index.search(StationSearchQuery(
            regionCode: "jp", needle: "留萌", rideDate: "2000-01-01",
            eligibility: .current, lineIDs: ["line-a"]), retired: [retired])
        #expect(currentOnly.retired.isEmpty)
    }

    @Test func companyFilterKeepsLinesWhoseOperatorConverts() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "東北本線", operatorName: "JR East", stations: [
                station("S1", name: "大宮", longitude: 139.6, latitude: 35.9),
            ]),
            sourceLine("line-b", name: "東海道本線", operatorName: "JR West", stations: [
                station("S2", name: "大宮", longitude: 135.5, latitude: 35.0),
            ]),
        ])
        let index = catalog.stationSearchIndex(regionCode: "jp")
        RegistryIdentityTestGate.withProvider({ region in
            guard region == "jp" else { return nil }
            return RegistryIdentity(bundle: RegistryBundle(region: "jp", run: 1, operatorRecords: [
                "op:jp:east": RegistryOperatorRecord(names: ["JR East"], label: "TEST-EAST", identity: "jp.jr-east"),
                "op:jp:west": RegistryOperatorRecord(names: ["JR West"], label: "TEST-WEST", identity: "jp.jr-west"),
            ]))
        }) {
            let east = index.search(StationSearchQuery(
                regionCode: "jp", needle: "大宮", companyName: "JR East"))
            #expect(east.lines.map(\.id) == ["line-a"])
            let unknown = index.search(StationSearchQuery(
                regionCode: "jp", needle: "大宮", companyName: "not-a-company"))
            #expect(unknown.lines.isEmpty)
        }
    }

    @Test func registryComplexIsOneSuggestionWithStationIDs() {
        let catalog = EditorCatalogBuilder.build([
            sourceLine("line-a", name: "南海本線", operatorName: "南海", stations: [
                station("N1", name: "住吉", longitude: 135.5, latitude: 34.6),
            ]),
            sourceLine("line-b", name: "六甲ライナー", operatorName: "神戸新交通", stations: [
                station("K1", name: "住吉", longitude: 135.3, latitude: 34.7),
            ]),
        ])
        let bundle = RegistryBundle(
            region: "jp", run: 1,
            stationCodes: ["N1": "st:jp:1", "K1": "st:jp:2"],
            operatorRecords: [
                "op:jp:1": RegistryOperatorRecord(names: ["南海"], label: "南海"),
                "op:jp:2": RegistryOperatorRecord(names: ["神戸新交通"], label: "神戸新交通"),
            ],
            stations: [
                "st:jp:1": RegistryStationRecord(
                    cx: "cx:jp:1", group: "G", codes: ["N1"], op: "op:jp:1", name: "住吉", lines: ["lp:1"]),
                "st:jp:2": RegistryStationRecord(
                    cx: "cx:jp:1", group: "G", codes: ["K1"], op: "op:jp:2", name: "住吉", lines: ["lp:2"]),
            ],
            complexes: [
                "cx:jp:1": RegistryComplexRecord(
                    group: "G", name: "住吉", stations: ["st:jp:1", "st:jp:2"], lon: 135.5, lat: 34.6),
            ],
            lineParts: [
                "lp:1": RegistryLinePartRecord(packageLine: "line-a", name: "南海本線", op: "op:jp:1", rank: 1),
                "lp:2": RegistryLinePartRecord(packageLine: "line-b", name: "六甲ライナー", op: "op:jp:2", rank: 2),
            ])
        RegistryIdentityTestGate.withProvider({ region in
            region == "jp" ? RegistryIdentity(bundle: bundle) : nil
        }) {
            let index = catalog.stationSearchIndex(
                regionCode: "jp", extraNames: ["N1": ["すみよし"]])
            let result = index.search(StationSearchQuery(regionCode: "jp", needle: "住吉"))
            #expect(result.suggestions.count == 1)
            #expect(result.suggestions[0].stationID == nil)
            #expect(result.suggestions[0].stationIDs == ["st:jp:1", "st:jp:2"])
            #expect(result.suggestions[0].qualifier == "(JP, 南海本線・六甲ライナー)")
            #expect(Set(result.lines.flatMap(\.hits).compactMap(\.stationID)) == ["st:jp:1", "st:jp:2"])
            let reading = index.search(StationSearchQuery(regionCode: "jp", needle: "すみよし"))
            #expect(reading.suggestions.count == 1)
            #expect(reading.suggestions[0].stationIDs == ["st:jp:1", "st:jp:2"])
        }
    }
}

private extension StationSearchHit {
    var currentCode: String {
        if case .current(let key, _) = subject { return key.sourceCode }
        return ""
    }

    var retiredID: String {
        if case .retired(let id) = subject { return id }
        return ""
    }
}

private func sourceLine(
    _ id: String,
    region: String = "jp",
    name: String = "本線",
    nameNorm: String? = nil,
    nameRoma: String? = nil,
    operatorName: String? = nil,
    operatorShort: String? = nil,
    stations: [EditorCatalogStationSource] = []
) -> EditorCatalogLineSource {
    EditorCatalogLineSource(
        regionCode: region, lineID: id, name: name, nameNorm: nameNorm, nameRoma: nameRoma,
        operatorName: operatorName, operatorShort: operatorShort, stations: stations)
}

private func station(
    _ sourceCode: String,
    name: String,
    nameRoma: String? = nil,
    longitude: Double = 0,
    latitude: Double = 0
) -> EditorCatalogStationSource {
    EditorCatalogStationSource(
        sourceCode: sourceCode, name: name, nameRoma: nameRoma, longitude: longitude, latitude: latitude)
}

private func identity(_ catalog: EditorCatalog, regions: [String]) -> [String] {
    regions.sorted().flatMap { region in
        catalog.operators(in: region).flatMap { op in
            [op.id] + catalog.lines(operatorID: op.id).filter { $0.regionCode == region }.flatMap { line in
                [region + "|" + line.id] + catalog.memberships(lineID: line.id, regionCode: region)
                    .map(\.membershipID)
            }
        }
    }
}
