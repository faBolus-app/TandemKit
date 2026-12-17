import Foundation
import Testing
import TandemMessages
@testable import TandemLink

/// Tandem's Mobi app's developer-menu writes on the link: refused by default, and in a DEBUG build with
/// `allowsDeveloperWrites` on, sent to a Mobi only, at exactly a `.destructive` grant, after the link holds,
/// under Tandem's checks. CreateHistoryLog is never sent.
@Suite struct DeveloperWriteLinkTests {
    /// The harness Mobi's serial (`LinkHarness.p2Unit`).
    static let serial = LinkHarness.p2Unit.serialNumber

    static var writes: [any Message] {
        [
            FactoryResetBRequest(serialNumber: serial), ActivateShelfModeRequest(),
            SendTipsControlGenericTestRequest(param1: 1, param2: 50, param3: 10, param4: 0, param5: 0, param6: 0)
        ]
    }
    static let createHistoryLog = CreateHistoryLogRequest(numberOfLogs: 322_432)

    func written(_ h: LinkHarness, _ message: any Message) -> Int {
        h.writes.filter { $0.characteristic == message.characteristic && $0.opCode == message.props.opCode }.count
    }

    /// By default none goes to a Mobi, whatever the grant, CreateHistoryLog (unsigned) included; nor does
    /// CreateHistoryLog go to a t:slim, which it reached as a read before.
    @Test func noneGoesByDefault() {
        var tslim = LinkHarness()
        tslim.makeReady()
        tslim.advance(by: tslim.state.holdWindow + 1)
        let refused = tslim.submit(Self.createHistoryLog, allowing: .destructive)
        #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed))
        #expect(written(tslim, Self.createHistoryLog) == 0)
        for message in Self.writes + [Self.createHistoryLog] {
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

    /// Turned on, CreateHistoryLog still never goes: its framing on a Mobi is on no record.
    @Test func turnedOnCreateHistoryLogStillNeverGoes() {
        var h = readyMobi()
        h.advance(by: h.state.holdWindow + 1)
        let id = h.submit(Self.createHistoryLog, allowing: .destructive)
        #expect(h.results[id] == .notSent(.signedWriteNotAllowed))
        #expect(written(h, Self.createHistoryLog) == 0)
    }

    /// The `.delivery` grant every bolus carries ranks above `.destructive`, but sends no developer write: only
    /// a grant of exactly `.destructive` does.
    @Test func aDeliveryGrantSendsNoDeveloperWrite() {
        for message in Self.writes {
            var h = readyMobi()
            h.advance(by: h.state.holdWindow + 1)
            let id = h.submit(message, allowing: .delivery)
            #expect(h.results[id] == .notSent(.writeBlocked(.destructive)), "\(type(of: message))")
            #expect(written(h, message) == 0, "\(type(of: message))")
        }
    }

    /// One answer recorded (a caller keeps the matrix) doesn't let the next go in the burst after connecting:
    /// a developer write always waits for the link to hold.
    @Test func aDeveloperWriteWaitsForTheHoldEvenWhenRecordedSupported() {
        for message in Self.writes {
            var support = SupportMatrix()
            support.record(.supported, for: MessageKey(message), on: LinkHarness.p2Unit, note: "answered before")
            var h = LinkHarness(config: Self.developerConfig())
            h.makeReady(
                model: .mobi, name: LinkHarness.mobiName, api: (3, 8), unit: LinkHarness.p2Unit, support: support,
                credentials: LinkHarness.mobiResume, modelNumber: PumpModel.mobi.modelNumber)
            let id = h.submit(message, allowing: .destructive)
            #expect(written(h, message) == 0, "\(type(of: message))")
            h.advance(by: h.state.holdWindow + 1)
            #expect(h.results[id] == nil, "\(type(of: message))")
            #expect(written(h, message) == 1, "\(type(of: message))")
            // Its reply still counts as a recorded-supported command's: waiting isn't being untested.
            #expect(h.state.connection?.inFlight?.pending?.untested == false, "\(type(of: message))")
        }
    }
    #endif

    /// The authenticator's path writes only an unsigned request on the authorization characteristic: anything
    /// else ends the authentication and is never written.
    @Test func theAuthenticationPathCarriesOnlyAuthenticationRequests() {
        var h = LinkHarness()
        h.apply(.power(.poweredOn))
        h.apply(
            .connect(
                PumpTarget(
                    peripheralID: LinkHarness.pumpID, model: .tslim,
                    credentials: .legacy(code: LinkHarness.legacyCode)), SupportMatrix()))
        h.apply(.connected(peripheralID: LinkHarness.pumpID, name: "tslim X2 ***693"))
        h.apply(.characteristicsDiscovered(Set(Characteristic.allCases)))
        for characteristic in ServiceUUID.notificationCharacteristics {
            h.apply(.subscription(characteristic, isNotifying: true, failed: false))
        }
        #expect(h.phase == .authenticating)
        h.apply(.authenticationRequest(ApiVersionRequest()))
        #expect(!h.writes.contains { $0.opCode == ApiVersionRequest.props.opCode })
        #expect(h.phase != .authenticating)
    }
}
