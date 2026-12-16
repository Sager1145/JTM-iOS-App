import Foundation
import Testing
@testable import RailBakeKit

/// The retired command line: the JTRP v2 pack subcommands are gone, so every invocation
/// (pack bake, `--report-of`, `--compare`, old flags) fails with the usage, never guesses.
@Suite("RailBakeCommand")
struct RailBakeCommandTests {

    final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []
        func add(_ line: String) { lock.lock(); storage.append(line); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return storage }
    }

    @Test("arguments that make no sense are refused with the usage, not guessed at")
    func refusals() {
        func status(_ arguments: [String]) -> (Int32, [String]) {
            let out = Lines()
            let code = RailBakeCommand.run(arguments: arguments) { out.add($0) }
            return (code, out.all)
        }
        for arguments in [
            [],
            ["--nonsense"],
            ["--builder-dir", "/tmp", "--region", "hk", "--inputs-sha256", "00", "--output", "/dev/null"],
            ["--report-of", "jp.railpack"],
            ["--compare", "a.railpack", "b.railpack"],
        ] {
            let (code, lines) = status(arguments)
            #expect(code != 0, "\(arguments)")
            #expect(lines.joined(separator: "\n").contains("retired"), "\(arguments)")
        }
    }

    @Test("--help prints the retired usage and succeeds")
    func help() {
        let out = Lines()
        #expect(RailBakeCommand.run(arguments: ["--help"]) { out.add($0) } == 0)
        #expect(out.all.joined(separator: "\n").contains("retired"))
    }
}
