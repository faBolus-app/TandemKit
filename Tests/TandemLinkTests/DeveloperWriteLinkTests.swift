import Foundation
import Testing
import TandemMessages
@testable import TandemLink

/// Tandem's Mobi app's developer-menu writes on the link: refused by default, and in a DEBUG build with
/// `allowsDeveloperWrites` on, sent to a Mobi only, at a `.destructive` grant, under Tandem's checks.
@Suite struct DeveloperWriteLinkTests {
    /// The harness Mobi's serial (`LinkHarness.p2Unit`).
    static let serial = LinkHarness.p2Unit.serialNumber

    static var writes: [any Message] {
        [
            FactoryResetBRequest(serialNumber: serial), ActivateShelfModeRequest(),
            SendTipsControlGenericTestRequest(param1: 1, param2: 50, param3: 10, param4: 0, param5: 0, param6: 0),
            CreateHistoryLogRequest(numberOfLogs: 322_432)
        ]
    }

    func written(_ h: LinkHarness, _ message: any Message) -> Int {
        h.writes.filter { $0.characteristic == message.characteristic && $0.opCode == message.props.opCode }.count
    }

    /// By default none goes to a Mobi, whatever the grant, CreateHistoryLog (unsigned) included.
    @Test func noneGoesByDefault() {
        for message in Self.writes {
            var h = LinkHarness.withMobi()
            h.makeMobiReady()
            let id = h.submit(message, allowing: .destructive)
            h.advance(by: h.state.holdWindow + 1)
            #expect(h.results[id] == .notSent(.signedWriteNotAllowed), "\(type(of: message))")
            #expect(written(h, message) == 0, "\(type(of: message))")
        }
    }

    #if DEBUG
    static func developerConfig() -> LinkConfiguration {
        var config = LinkConfiguration()
        config.supportedModels = [.tslim, .mobi]
        config.allowsDeveloperWrites = true
        return config
    }

    func readyMobi() -> LinkHarness {
        var h = LinkHarness(config: Self.developerConfig())
        h.makeMobiReady()
        return h
    }

    @Test func theSettingIsOffByDefault() {
        #expect(!LinkConfiguration().allowsDeveloperWrites)
    }

    /// Turned on, each goes to a Mobi once at `.destructive` and not below, after the link holds (none is on a
    /// Mobi's record).
    @Test func turnedOnEachGoesToAMobiAtADestructiveGrantOnceTheLinkHolds() {
        for message in Self.writes {
            var h = readyMobi()
            let blocked = h.submit(message, allowing: .settings)
            #expect(h.results[blocked] == .notSent(.writeBlocked(.destructive)), "\(type(of: message))")
            let id = h.submit(message, allowing: .destructive)
            #expect(written(h, message) == 0, "\(type(of: message))")
            h.advance(by: h.state.holdWindow + 1)
            #expect(h.results[id] == nil, "\(type(of: message))")
            #expect(written(h, message) == 1, "\(type(of: message))")
        }
    }

    /// Turned on, a t:slim and a pump of unknown model still get none.
    @Test func turnedOnNoTslimOrUnknownPumpGetsOne() {
        for message in Self.writes {
            var tslim = LinkHarness(config: Self.developerConfig())
            tslim.makeReady(api: (3, 8), modelNumber: PumpModel.tslim.modelNumber)
            let refused = tslim.submit(message, allowing: .destructive)
            #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed), "\(type(of: message))")

            var unknown = LinkHarness(config: Self.developerConfig())
            unknown.makeReady(model: nil, name: nil)
            let alsoRefused = unknown.submit(message, allowing: .destructive)
            #expect(unknown.results[alsoRefused] == .notSent(.signedWriteNotAllowed), "\(type(of: message))")
        }
    }

    /// FactoryResetB goes only with the connected pump's serial, Tandem's key and shelf mode off.
    @Test func factoryResetBGoesOnlyInTandemsFormForThisPump() {
        var h = readyMobi()
        let otherPump = h.submit(FactoryResetBRequest(serialNumber: Self.serial + 1), allowing: .destructive)
        #expect(h.results[otherPump] == .notSent(.unsupported))
        let otherKey = h.submit(
            FactoryResetBRequest(key: 12345, serialNumber: Self.serial, enableShelfMode: false), allowing: .destructive)
        #expect(h.results[otherKey] == .notSent(.signedWriteNotAllowed))
        let shelf = h.submit(
            FactoryResetBRequest(key: FactoryResetBRequest.tandemKey, serialNumber: Self.serial, enableShelfMode: true),
            allowing: .destructive)
        #expect(h.results[shelf] == .notSent(.signedWriteNotAllowed))
        h.advance(by: h.state.holdWindow + 1)
        #expect(h.writes(of: FactoryResetBRequest.self) == 0)
    }

    /// CreateHistoryLog is unsigned, but a write: an op-77 for it isn't retried as a read's would be, since
    /// each one sent fills the history again.
    @Test func createHistoryLogIsNeverRetried() {
        var h = readyMobi()
        _ = h.submit(CreateHistoryLogRequest(numberOfLogs: 322_432), allowing: .destructive)
        let pending = h.state.connection?.queue.first { $0.request.message is CreateHistoryLogRequest }
        #expect(pending?.attemptsLeft == 0)
    }

    /// Nor is it a read probe: an op-77 for it doesn't end probing, and probing already ended doesn't stop it.
    @Test func createHistoryLogIsNotAProbe() {
        var h = readyMobi()
        h.advance(by: h.state.holdWindow + 1)
        _ = h.submit(CreateHistoryLogRequest(numberOfLogs: 322_432), allowing: .destructive)
        #expect(h.writes(of: CreateHistoryLogRequest.self) == 1)
        h.replyError(code: 6, request: CreateHistoryLogRequest.props.opCode)
        h.advance(by: 1)
        #expect(h.state.connection?.probingStopped == false)

        var stopped = readyMobi()
        stopped.advance(by: stopped.state.holdWindow + 1)
        stopped.state.connection?.probingStopped = true
        let id = stopped.submit(CreateHistoryLogRequest(numberOfLogs: 322_432), allowing: .destructive)
        #expect(stopped.results[id] == nil)
        #expect(stopped.writes(of: CreateHistoryLogRequest.self) == 1)
    }
    #endif
}
