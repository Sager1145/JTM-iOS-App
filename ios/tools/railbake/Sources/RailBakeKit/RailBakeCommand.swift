import Foundation

/// The `RailBake` command line. Lives in the library so its argument handling is testable; the
/// executable's `main.swift` only calls ``run(arguments:)``.
///
/// The JTRP v2 pack subcommands (bake, `--report-of`, `--compare`, `--budgets`) were retired
/// on 2026-12-12 (plan decision 6): RLPK/TRPK is the only shipping format now. Every invocation
/// therefore fails with the usage below (`--help` aside), so a stale script fails loudly instead
/// of silently doing nothing. The host-side stroke bake (`RegionBake` / `DisplayInput` in this
/// library) is unaffected and remains a library API; it never had a CLI subcommand.
public enum RailBakeCommand {

    public static let usage = """
        usage: RailBake [--help]
        The JTRP v2 pack pipeline is retired (2026-12-12, plan decision 6): RLPK/TRPK is the
        only shipping format. RegionBake remains available as a RailBakeKit library API.
        """

    public struct Failure: Error, CustomStringConvertible {
        public var description: String
    }

    /// Runs one command; returns the process exit status and writes its output to `out`.
    public static func run(arguments: [String], out: @escaping (String) -> Void) -> Int32 {
        if arguments == ["--help"] || arguments == ["-h"] {
            out(usage)
            return 0
        }
        do {
            try execute(arguments: arguments, out: out)
            return 0
        } catch let failure as Failure {
            out("RailBake: \(failure.description)")
            return 2
        } catch {
            out("RailBake: \(error)")
            return 1
        }
    }

    static func execute(arguments: [String], out: @escaping (String) -> Void) throws {
        throw Failure(description: usage)
    }
}
