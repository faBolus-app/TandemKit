import Foundation
import TandemMessages
import Testing

@testable import TandemBench

/// The committed coverage matrix is the planner's output plus the bench's real results. It went stale before
/// (its Mobi cells kept the old "eight allowed signed writes" note after the Mobi's table grew), so this
/// regenerates it in memory and fails until the files match. `UPDATE_COVERAGE_MATRIX=1` rewrites them.
@Suite struct BenchCoverageArtifactTests {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("bench-coverage")
    static let jsonURL = directory.appendingPathComponent("COVERAGE-MATRIX.json")
    static let markdownURL = directory.appendingPathComponent("COVERAGE-MATRIX.md")

    /// Today's date where the matrix is regenerated, as the day's start: the stamp a replanned placeholder
    /// gets. Only the update writes it; the check compares cells that didn't change, which keep their own.
    static var today: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'00:00:00'Z'"
        return formatter.string(from: Date())
    }

    static func committed() throws -> BenchCoverageMatrix {
        try JSONDecoder().decode(BenchCoverageMatrix.self, from: Data(contentsOf: jsonURL))
    }

    @Test func theCommittedMatrixIsWhatThePlannerSaysNow() throws {
        let matrix = BenchCoverageArtifact.replanned(try Self.committed(), timestamp: Self.today)
        let json = try BenchCoverageArtifact.json(matrix)
        let markdown = BenchCoverageArtifact.markdown(matrix)
        if ProcessInfo.processInfo.environment["UPDATE_COVERAGE_MATRIX"] == "1" {
            try json.write(to: Self.jsonURL, options: .atomic)
            try Data(markdown.utf8).write(to: Self.markdownURL, options: .atomic)
            return
        }
        let stale =
            "stale: run UPDATE_COVERAGE_MATRIX=1 swift test --package-path Bench --filter BenchCoverageArtifactTests"
        #expect(try Data(contentsOf: Self.jsonURL) == json, "COVERAGE-MATRIX.json is \(stale)")
        #expect(try String(contentsOf: Self.markdownURL, encoding: .utf8) == markdown, "COVERAGE-MATRIX.md is \(stale)")
    }

    /// Every committed cell belongs to a session the regeneration replans, so none is dropped unnoticed.
    @Test func everyCommittedCellBelongsToASession() throws {
        let sessions = Set(BenchCoverageArtifact.sessions.map(BenchCoverageArtifact.sessionKey))
        for cell in try Self.committed().cells.values {
            #expect(sessions.contains(BenchCoverageArtifact.sessionKey(cell)), "\(cell.key) is in no session")
        }
    }

    /// A recorded session is evidence, placeholders and all: replanning leaves every cell of it alone, even one
    /// the planner would now classify differently, and even a synthetic row the planner never makes.
    @Test func aRecordedSessionIsKeptAsRecorded() throws {
        let committed = try Self.committed()
        let out = BenchCoverageArtifact.replanned(committed, timestamp: "T9")
        let recorded = Set(BenchCoverageArtifact.recordedSessions.map(BenchCoverageArtifact.sessionKey))
        let kept = committed.cells.filter { recorded.contains(BenchCoverageArtifact.sessionKey($0.value)) }
        #expect(!kept.isEmpty)
        for (key, cell) in kept { #expect(out.cells[key] == cell, "\(key)") }
    }

    /// In a planned session a real result outlives any replanning; a placeholder takes today's plan and stamp
    /// only when it changed.
    @Test func replanningKeepsRealResultsAndRefreshesPlaceholders() {
        let session = BenchCoverageArtifact.plannedSessions[0]
        let planned = BenchCoverage.planSession(session, timestamp: "T1")
        var matrix = BenchCoverageMatrix()
        var pass = planned[0]
        pass.state = .pass
        pass.note = "answered on the bench"
        pass.timestamp = "T0"
        matrix.record(pass)
        var stale = planned[1]
        stale.note = "an old note"
        stale.timestamp = "T0"
        matrix.cells[stale.key] = stale
        var same = planned[2]
        same.timestamp = "T0"
        matrix.cells[same.key] = same
        var gone = planned[3]
        gone.command = "NoLongerARequest"
        matrix.cells[gone.key] = gone

        let out = BenchCoverageArtifact.replanned(matrix, timestamp: "T2")
        #expect(out.cells[pass.key] == pass)
        #expect(out.cells[stale.key]?.note == planned[1].note)
        #expect(out.cells[stale.key]?.timestamp == "T2")
        #expect(out.cells[same.key]?.timestamp == "T0")
        #expect(out.cells[gone.key] == nil)
        let inSession = out.cells.values.filter {
            BenchCoverageArtifact.sessionKey($0) == BenchCoverageArtifact.sessionKey(session)
        }
        #expect(inSession.count == planned.count)
    }

    /// The Mobi cells follow the Mobi's signed-write table: none of its writes reads as never sent.
    @Test func theMobiCellsFollowTheMobisTable() throws {
        let matrix = try Self.committed()
        let table = SupportMatrix.allowedSignedWrites[.mobi] ?? []
        for cell in matrix.cells.values where cell.model == "mobi" {
            #expect(!cell.note.contains("eight"), "\(cell.key): \(cell.note)")
            guard let type = BenchCommandCatalog.typesByName[cell.command],
                table.contains(MessageKey(characteristic: type.props.characteristic, opCode: type.props.opCode))
            else { continue }
            #expect(!cell.note.contains("never sent"), "\(cell.key): \(cell.note)")
        }
    }
}
