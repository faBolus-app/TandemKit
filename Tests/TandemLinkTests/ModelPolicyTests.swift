import Foundation
import Testing
import TandemMessages
@testable import TandemLink

/// Identification and the per-model link policy: what a Mobi gets, and that a t:slim keeps what it had.
@Suite struct ModelPolicyTests {
    static let id = LinkHarness.pumpID
    static let pumpTime: UInt32 = 586_961_779
    let drop = BluetoothError(domain: "CBErrorDomain", code: 7)

    func readyMobi() -> LinkHarness {
        var h = LinkHarness.withMobi()
        h.makeMobiReady(pumpTime: Self.pumpTime)
        return h
    }

    func readyTslim() -> LinkHarness {
        var h = LinkHarness.withMobi()
        h.makeReady(pumpTime: Self.pumpTime, modelNumber: PumpModel.tslim.modelNumber)
        return h
    }

    /// A signed reply whose trailer doesn't verify: signed under another key, as another app's would be.
    func unverified(_ h: inout LinkHarness, _ message: any Message, txId: UInt8? = nil) {
        h.notify(message, txId: txId ?? h.lastWrite!.txId, signedAt: Self.pumpTime, key: [0xBA, 0xD0])
    }

    /// The 4-byte notice with these bits.
    func notice(_ events: QualifyingEvent) -> [UInt8] { le32(events.rawValue) }

    // MARK: Identification

    @Test func aTslimThatReportsItsModelNumberIsReady() {
        let h = readyTslim()
        #expect(h.phase == .ready)
        #expect(h.state.connection?.identity.model == .tslim)
        #expect(h.state.connection?.identity.reportedModelNumber == 1_000_354)
    }

    /// A t:slim's firmware may report a model number nobody has captured; it connects as before.
    @Test func aTslimWithAModelNumberNotOnRecordStillConnects() {
        var h = LinkHarness()
        h.makeReady(modelNumber: 1_234_567)
        #expect(h.phase == .ready)
        var zero = LinkHarness()
        zero.makeReady()
        #expect(zero.phase == .ready)
        #expect(zero.state.connection?.identity.reportedModelNumber == 0)
    }

    /// A pump named a t:slim that reports a Mobi's model number is refused, not taken for a Mobi.
    @Test func anotherModelsNumberRefusesTheConnection() {
        var h = LinkHarness.withMobi()
        h.makeReady(modelNumber: PumpModel.mobi.modelNumber)
        #expect(h.phase == .failed(.modelNumberMismatch(model: .tslim, reported: 1_004_000)))
        #expect(h.state.connection == nil)
        #expect(h.allEvents.contains { if case .disconnected(.identityRejected, _) = $0 { true } else { false } })
        #expect(!h.allEvents.contains { if case .ready = $0 { true } else { false } })

        var mobi = LinkHarness.withMobi()
        mobi.makeReady(
            model: .mobi, name: LinkHarness.mobiName, api: (3, 8), credentials: LinkHarness.mobiResume,
            modelNumber: PumpModel.tslim.modelNumber)
        #expect(mobi.phase == .failed(.modelNumberMismatch(model: .mobi, reported: 1_000_354)))
    }

    /// A Mobi must report its own number: one not on record, or none, refuses.
    @Test func aMobiMustReportItsOwnModelNumber() {
        var h = LinkHarness.withMobi()
        h.makeReady(model: .mobi, name: LinkHarness.mobiName, api: (3, 8), credentials: LinkHarness.mobiResume)
        #expect(h.phase == .failed(.modelNumberMismatch(model: .mobi, reported: 0)))
    }

    @Test func aMobiReportingItsNumberInsideItsApiWindowIsReady() {
        for api in [(3, 8), (3, 9), (3, 11)] {
            var h = LinkHarness.withMobi()
            h.makeMobiReady(api: api)
            #expect(h.phase == .ready, "API \(api)")
            #expect(h.state.connection?.identity.model == .mobi)
        }
    }

    /// A Mobi's API window: 3.8 up to below 4.0. A Mobi at 3.5 or 3.6 (on record) is refused, and so is one
    /// updated to 4.0, until the window is widened on evidence.
    @Test func aMobiOutsideItsApiWindowIsRefused() {
        for api in [(3, 5), (3, 6), (4, 0)] {
            var h = LinkHarness.withMobi()
            h.makeMobiReady(api: api)
            #expect(
                h.phase == .failed(.unsupportedAPI(model: .mobi, ApiVersion(major: api.0, minor: api.1))), "API \(api)")
            #expect(h.state.connection == nil)
        }
    }

    /// A t:slim has no API window: API 2.5 and 4.0 both connect.
    @Test func aTslimHasNoApiWindow() {
        for api in [(2, 5), (3, 4), (4, 0), (5, 0)] {
            var h = LinkHarness()
            h.makeReady(api: api)
            #expect(h.phase == .ready, "API \(api)")
        }
    }

    /// By default the release connects to the t:slim only; the app turns the Mobi on.
    @Test func aMobiIsRefusedUntilTheAppTurnsItOn() {
        #expect(LinkConfiguration().supportedModels == [.tslim])
        var stored = LinkHarness()
        stored.apply(.power(.poweredOn))
        stored.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: .mobi, credentials: LinkHarness.mobiResume), SupportMatrix()))
        #expect(stored.phase == .failed(.unsupportedModel(.mobi)))

        var named = LinkHarness()
        named.apply(.power(.poweredOn))
        named.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: nil, credentials: LinkHarness.mobiResume), SupportMatrix()))
        named.apply(.connected(peripheralID: Self.id, name: LinkHarness.mobiName))
        #expect(named.phase == .failed(.unsupportedModel(.mobi)))
    }

    /// A pump with no name and no stored model takes the model its number names, and is then held to it.
    @Test func aPumpWithNoNameTakesTheModelItsNumberNames() {
        var mobi = LinkHarness()
        mobi.makeReady(model: nil, name: nil, credentials: LinkHarness.mobiResume, modelNumber: 1_004_000)
        #expect(mobi.phase == .failed(.unsupportedModel(.mobi)))

        var tslim = LinkHarness()
        tslim.makeReady(model: nil, name: nil, modelNumber: 1_000_354)
        #expect(tslim.phase == .ready)
        #expect(tslim.state.connection?.identity.model == .tslim)

        var unknown = LinkHarness()
        unknown.makeReady(model: nil, name: nil)
        #expect(unknown.phase == .ready)
        #expect(unknown.state.connection?.identity.model == nil)
    }

    @Test func aNameThatContradictsTheStoredModelIsStillRefused() {
        var h = LinkHarness.withMobi()
        h.apply(.power(.poweredOn))
        h.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: .tslim, credentials: LinkHarness.mobiResume), SupportMatrix()))
        h.apply(.connected(peripheralID: Self.id, name: LinkHarness.mobiName))
        #expect(h.phase == .failed(.identityMismatch(stored: .tslim, seen: .mobi)))
    }

    @Test func identifyNeverReclassifies() {
        var config = LinkConfiguration()
        config.supportedModels = [.tslim, .mobi]
        let named = PumpIdentity(advertisedName: "tslim X2 ***693", apiVersion: .v2_5, reportedModelNumber: 1_004_000)
        #expect(
            identify(named, stored: nil, config: config)
                == .failure(.modelNumberMismatch(model: .tslim, reported: 1_004_000)))
        let stored = PumpIdentity(apiVersion: .mobi_v3_8, reportedModelNumber: 1_000_354)
        #expect(
            identify(stored, stored: .mobi, config: config)
                == .failure(.modelNumberMismatch(model: .mobi, reported: 1_000_354)))
    }

    // MARK: Pairing

    /// A Mobi takes J-PAKE only: a 16-character code is refused before a byte is sent.
    @Test func aMobiRefusesALegacyCode() {
        var stored = LinkHarness.withMobi()
        stored.apply(.power(.poweredOn))
        stored.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: .mobi, credentials: .legacy(code: LinkHarness.legacyCode)),
                SupportMatrix()))
        #expect(stored.phase == .failed(.pairingSchemeNotAllowed(.mobi)))
        #expect(!stored.allCommands.contains(.connect(Self.id)))

        var named = LinkHarness.withMobi()
        named.apply(.power(.poweredOn))
        named.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: nil, credentials: .legacy(code: LinkHarness.legacyCode)),
                SupportMatrix()))
        named.apply(.connected(peripheralID: Self.id, name: LinkHarness.mobiName))
        #expect(named.phase == .failed(.pairingSchemeNotAllowed(.mobi)))
        #expect(!named.all.contains { if case .startAuthentication = $0 { true } else { false } })
    }

    @Test func aMobiTakesAJpakeCodeAndAResume() {
        for credentials in [PairingCredentials.jpake(code: "123456"), LinkHarness.mobiResume] {
            var h = LinkHarness.withMobi()
            h.apply(.power(.poweredOn))
            h.apply(
                .connect(PumpTarget(peripheralID: Self.id, model: .mobi, credentials: credentials), SupportMatrix()))
            h.connectAndAuthenticate(name: LinkHarness.mobiName)
            #expect(h.phase == .handshaking)
        }
    }

    @Test func aTslimTakesBothSchemes() {
        #expect(ModelLinkPolicy.tslim.pairingSchemes == [.legacy, .jpake])
        #expect(ModelLinkPolicy.mobi.pairingSchemes == [.jpake])
    }

    // MARK: Hold and reconnect

    @Test func theHoldWindowIsPerModel() {
        let mobi = readyMobi()
        #expect(mobi.timers[.hold] == mobi.now + 20)
        let tslim = readyTslim()
        #expect(tslim.timers[.hold] == tslim.now + 10)
    }

    /// A Mobi reconnects at once after a drop of a ready link, as jwoglom's driver does; a second drop
    /// before the link holds climbs the ladder.
    @Test func aMobiReconnectsAtOnceAfterADrop() {
        var h = readyMobi()
        h.advance(by: 25)  // held
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.phase == .connecting)
        #expect(h.commands.contains(.connect(Self.id)))
        #expect(h.timers[.backoff] == nil)

        h.connectAndAuthenticate(name: LinkHarness.mobiName)
        h.answerHandshake(api: (3, 8), unit: LinkHarness.p2Unit, modelNumber: 1_004_000)
        #expect(h.phase == .ready)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.phase == .backingOff)
        #expect(h.timers[.backoff] != nil)
    }

    /// A Mobi that drops before it is ready still waits: only a ready link's first drop is at once.
    @Test func aMobiDropBeforeReadyWaits() {
        var h = LinkHarness.withMobi()
        h.apply(.power(.poweredOn))
        h.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: .mobi, credentials: LinkHarness.mobiResume), SupportMatrix()))
        h.connectAndAuthenticate(name: LinkHarness.mobiName)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.phase == .backingOff)
    }

    @Test func aTslimKeepsItsCooldownAfterADrop() {
        var h = readyTslim()
        h.advance(by: 15)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.phase == .backingOff)
        #expect(h.timers[.backoff] == h.now + 1)
    }

    // MARK: Bit 19

    /// On a Mobi, a notice with bit 19 holds every request not yet written, a cancel included, with no time
    /// limit, until a notice without it.
    @Test func bit19PausesAMobisRequestsUntilTheNextNoticeWithoutIt() {
        var h = readyMobi()
        h.advance(by: 25)
        h.apply(.notified(.qualifyingEvents, notice([.pumpCommunicationsSuspended, .bolusChange])))
        #expect(h.state.connection?.requestsPaused == true)
        let read = h.submit(CurrentBolusStatusRequest())
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 0)
        #expect(h.writes(of: CancelBolusRequest.self) == 0)
        h.advance(by: 600)  // no time limit, and a queued request's deadline hasn't started
        #expect(h.results[read] == nil && h.results[cancel] == nil)
        // Another notice with the bit keeps the pause.
        h.apply(.notified(.qualifyingEvents, notice([.pumpCommunicationsSuspended])))
        #expect(h.writes(of: CancelBolusRequest.self) == 0)
        h.apply(.notified(.qualifyingEvents, notice(.alert)))
        #expect(h.state.connection?.requestsPaused == false)
        #expect(h.writes(of: CancelBolusRequest.self) == 1)  // the cancel jumped ahead of the read
    }

    /// A request already written when bit 19 comes runs on: its reply still answers it.
    @Test func bit19DoesntHoldARequestAlreadyWritten() {
        var h = readyMobi()
        let read = h.submit(CurrentBolusStatusRequest())
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)
        let write = h.lastWrite!
        h.apply(.notified(.qualifyingEvents, notice(.pumpCommunicationsSuspended)))
        h.notify(CurrentBolusStatusResponse(cargo: [UInt8](repeating: 0, count: 15)), txId: write.txId)
        guard case .reply = h.results[read] else {
            Issue.record("expected a reply, got \(String(describing: h.results[read]))")
            return
        }
    }

    /// The pause ends with the connection, and on authenticating.
    @Test func bit19EndsOnADisconnect() {
        var h = readyMobi()
        h.advance(by: 25)
        h.apply(.notified(.qualifyingEvents, notice(.pumpCommunicationsSuspended)))
        let read = h.submit(CurrentBolusStatusRequest())
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.results[read] == .notSent(.connectionLost))
        h.connectAndAuthenticate(name: LinkHarness.mobiName)
        h.answerHandshake(api: (3, 8), unit: LinkHarness.p2Unit, modelNumber: 1_004_000)
        #expect(h.state.connection?.requestsPaused == false)
        _ = h.submit(CurrentBolusStatusRequest())
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)
    }

    @Test func bit19BeforeAuthenticatingIsCleared() {
        var h = LinkHarness.withMobi()
        h.apply(.power(.poweredOn))
        h.apply(
            .connect(
                PumpTarget(peripheralID: Self.id, model: .mobi, credentials: LinkHarness.mobiResume), SupportMatrix()))
        h.apply(.connected(peripheralID: Self.id, name: LinkHarness.mobiName))
        h.apply(.characteristicsDiscovered(Set(Characteristic.allCases)))
        h.apply(.notified(.qualifyingEvents, notice(.pumpCommunicationsSuspended)))
        #expect(h.state.connection?.requestsPaused == true)
        for characteristic in ServiceUUID.notificationCharacteristics {
            h.apply(.subscription(characteristic, isNotifying: true, failed: false))
        }
        #expect(h.phase == .authenticating)
        #expect(h.state.connection?.requestsPaused == false)
    }

    /// Bit 19 is ignored on a t:slim.
    @Test func aTslimIgnoresBit19() {
        var h = readyTslim()
        h.apply(.notified(.qualifyingEvents, notice(.pumpCommunicationsSuspended)))
        #expect(h.state.connection?.requestsPaused == false)
        _ = h.submit(CurrentBolusStatusRequest())
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)
    }

    // MARK: Cancel

    /// On a Mobi a cancel is written while the bolus ahead of it still waits for its reply, and each reply
    /// answers its own request by txId.
    @Test func aMobiCancelIsWrittenAheadOfAnUnansweredRequest() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let bolusWrite = h.lastWrite!
        let read = h.submit(CurrentBolusStatusRequest())
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        #expect(h.writes(of: CancelBolusRequest.self) == 1)
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 0)
        let cancelWrite = h.lastWrite!
        #expect(cancelWrite.txId != bolusWrite.txId)

        unverified(&h, CancelBolusResponse(cargo: [0, 7, 0, 0, 0]), txId: cancelWrite.txId)
        guard case .reply(let cancelled) = h.results[cancel] else {
            Issue.record("expected the cancel's reply, got \(String(describing: h.results[cancel]))")
            return
        }
        #expect(cancelled.unverifiedSignature)
        #expect(h.results[bolus] == nil)
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 0)  // the permission still holds the wire

        unverified(&h, BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]), txId: bolusWrite.txId)
        guard case .reply = h.results[bolus] else {
            Issue.record("expected the permission's reply")
            return
        }
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)
        #expect(h.results[read] == nil)
    }

    /// While a jumped cancel waits, nothing else is written beside it, even once the request it overtook
    /// has answered.
    @Test func nothingJoinsAJumpedCancelThatWaits() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let bolusWrite = h.lastWrite!
        _ = h.submit(CurrentBolusStatusRequest())
        _ = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        let cancelWrite = h.lastWrite!
        unverified(&h, BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]), txId: bolusWrite.txId)
        guard case .reply = h.results[bolus] else {
            Issue.record("expected the permission's reply")
            return
        }
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 0)
        unverified(&h, CancelBolusResponse(cargo: [0, 7, 0, 0, 0]), txId: cancelWrite.txId)
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)
    }

    @Test func theLinkStateReportsThePumpsHoldWindow() {
        #expect(readyMobi().state.holdWindow == 20)
        #expect(readyTslim().state.holdWindow == 10)
        #expect(LinkConfiguration().holdWindow == 10)
    }

    /// A drop with both out leaves both unknown; nothing is resent.
    @Test func aDropWithACancelOutLeavesBothUnknown() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.results[bolus] == .unknown(.connectionLost))
        #expect(h.results[cancel] == .unknown(.connectionLost))
    }

    @Test func aJumpedCancelHasItsOwnDeadline() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery, deadline: 60)
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery, deadline: 5)
        h.advance(by: 5)
        #expect(h.results[cancel] == .unknown(.timedOut))
        #expect(h.results[bolus] == nil)
    }

    /// A write failure that names no txId can't be pinned on either request, so both become unknown.
    @Test func aWriteFailureWithNoTxIdEndsBoth() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        h.apply(.writeFailed(.control, txId: nil))
        #expect(h.results[bolus] == .unknown(.writeFailed))
        #expect(h.results[cancel] == .unknown(.writeFailed))
    }

    /// Both requests out can draw an op-77 inside one settle window; each still gets exactly one result.
    @Test func twoOp77sInOneWindowAnswerBothRequests() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let bolusWrite = h.lastWrite!
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        let cancelWrite = h.lastWrite!
        h.notify(
            ControlError(cargo: [CancelBolusRequest.props.opCode, 7]), txId: cancelWrite.txId, signedAt: Self.pumpTime)
        h.notify(
            ControlError(cargo: [BolusPermissionRequest.props.opCode, 7]), txId: bolusWrite.txId,
            signedAt: Self.pumpTime)
        h.advance(by: 1)
        #expect(h.results[cancel] == .pumpError(ErrorResponse(cargo: [CancelBolusRequest.props.opCode, 7])))
        #expect(h.results[bolus] == .pumpError(ErrorResponse(cargo: [BolusPermissionRequest.props.opCode, 7])))
    }

    /// On a t:slim a cancel waits its turn behind an unanswered request, as before.
    @Test func aTslimCancelWaitsItsTurn() {
        var h = readyTslim()
        _ = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let bolusWrite = h.lastWrite!
        _ = h.submit(CurrentBolusStatusRequest())
        _ = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        #expect(h.writes(of: CancelBolusRequest.self) == 0)
        h.notify(BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]), txId: bolusWrite.txId, signedAt: Self.pumpTime + 1)
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)  // first in, first out
        #expect(h.writes(of: CancelBolusRequest.self) == 0)
    }

    // MARK: Reply matching and signatures

    /// On a Mobi an op-77 must name the request it refuses: one naming another opcode (another app's,
    /// say) doesn't answer it.
    @Test func aMobiOp77MustNameItsRequest() {
        var h = readyMobi()
        let read = h.submit(CurrentBolusStatusRequest())
        let write = h.lastWrite!
        h.notify(ErrorResponse(cargo: [CurrentBasalStatusRequest.props.opCode, 6]), txId: write.txId)
        #expect(h.results[read] == nil)
        #expect(h.events.contains { if case .unsolicited = $0 { true } else { false } })
        h.notify(ErrorResponse(cargo: [CurrentBolusStatusRequest.props.opCode, 6]), txId: write.txId)
        h.advance(by: 1)
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [CurrentBolusStatusRequest.props.opCode, 6])))
    }

    /// A t:slim's op-77 answers by txId alone: P1 sent a zero where the request's opcode would be.
    @Test func aTslimOp77NeedNotNameItsRequest() {
        var h = readyTslim()
        let read = h.submit(CurrentBolusStatusRequest())
        h.replyError(code: 6, request: 0)
        h.advance(by: 1)
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [0, 6])))
    }

    /// A Mobi's signed reply that doesn't verify is taken, marked unverified; one that verifies is still
    /// checked for freshness.
    @Test func aMobiSignedReplyNeedNotVerify() {
        var unsigned = readyMobi()
        let id = unsigned.submit(BolusPermissionRequest(), allowing: .delivery)
        unverified(&unsigned, BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]))
        guard case .reply(let r) = unsigned.results[id] else {
            Issue.record("expected a reply, got \(String(describing: unsigned.results[id]))")
            return
        }
        #expect(r.unverifiedSignature && r.signedPumpTime == nil)

        var verified = readyMobi()
        let fresh = verified.submit(BolusPermissionRequest(), allowing: .delivery)
        verified.reply(BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]), signedAt: Self.pumpTime + 1)
        guard case .reply(let v) = verified.results[fresh] else {
            Issue.record("expected a reply")
            return
        }
        #expect(!v.unverifiedSignature && v.signedPumpTime == Self.pumpTime + 1)

        var stale = readyMobi()
        let old = stale.submit(BolusPermissionRequest(), allowing: .delivery)
        stale.reply(BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]), signedAt: Self.pumpTime - 3_600)
        #expect(stale.results[old] == .unknown(.staleSignedReply))
    }

    /// An op-77 on CONTROL that doesn't verify is never a refusal, on a Mobi either.
    @Test func aMobiUnverifiedOp77IsNotARefusal() {
        var h = readyMobi()
        let id = h.submit(BolusPermissionRequest(), allowing: .delivery)
        h.reply(UnsignedControlError(cargo: [BolusPermissionRequest.props.opCode, 3]))
        guard case .unknown(.unverifiedError) = h.results[id] else {
            Issue.record("expected an unverified error, got \(String(describing: h.results[id]))")
            return
        }
    }

    /// A t:slim's signed reply must verify, as before.
    @Test func aTslimSignedReplyMustVerify() {
        var h = readyTslim()
        let id = h.submit(BolusPermissionRequest(), allowing: .delivery)
        unverified(&h, BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]))
        #expect(h.results[id] == .unknown(.invalidReply))
    }

    /// A Mobi's signed reply with no trailer isn't taken, unverified or otherwise.
    @Test func aMobiSignedReplyWithNoTrailerIsNotTaken() {
        var h = readyMobi()
        let id = h.submit(BolusPermissionRequest(), allowing: .delivery)
        h.reply(UnsignedPermissionReply(cargo: [0, 7, 0, 0, 0, 0]))
        #expect(h.results[id] == .unknown(.invalidReply))
    }

    /// A second op-77 inside the settle window doesn't cost the first its verdict: once the window passes
    /// with the link up, a BAD_OPCODE is still recorded, and both requests get their errors.
    @Test func anOverlappingOp77IsStillClassified() {
        var h = readyMobi()
        let bolus = h.submit(BolusPermissionRequest(), allowing: .delivery)
        let bolusWrite = h.lastWrite!
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        let cancelWrite = h.lastWrite!
        h.notify(
            ControlError(cargo: [BolusPermissionRequest.props.opCode, 6]), txId: bolusWrite.txId,
            signedAt: Self.pumpTime)
        h.notify(
            ControlError(cargo: [CancelBolusRequest.props.opCode, 7]), txId: cancelWrite.txId, signedAt: Self.pumpTime)
        #expect(h.results[bolus] == nil)  // its verdict waits: a drop inside the window would answer it
        h.advance(by: 1)
        #expect(h.results[bolus] == .pumpError(ErrorResponse(cargo: [BolusPermissionRequest.props.opCode, 6])))
        let entry = h.state.support.entry(
            for: BolusPermissionRequest(), unit: LinkHarness.p2Unit, model: .mobi, apiVersion: .mobi_v3_8)
        #expect(entry.status == .unsupported)
        #expect(h.results[cancel] == .pumpError(ErrorResponse(cargo: [CancelBolusRequest.props.opCode, 7])))
    }

    /// An overlapping undefined-code op-77 on a read keeps its retry.
    @Test func anOverlappingOp77KeepsAReadsRetry() {
        var h = readyMobi()
        let read = h.submit(CurrentBolusStatusRequest())
        let readWrite = h.lastWrite!
        _ = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        let cancelWrite = h.lastWrite!
        h.notify(ErrorResponse(cargo: [CurrentBolusStatusRequest.props.opCode, 0]), txId: readWrite.txId)
        h.notify(
            ControlError(cargo: [CancelBolusRequest.props.opCode, 7]), txId: cancelWrite.txId, signedAt: Self.pumpTime)
        #expect(h.results[read] == nil)
        h.advance(by: 1)
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 2)
    }

    // MARK: A drop after two overlapping op-77s

    /// A read (a probe when `probe`) is written, a cancel jumps ahead of its reply, the read draws an op-77
    /// with `code`, then the cancel draws one, `gap` seconds later.
    func overlap(
        code: UInt8, probe: Bool = false, gap: Double = 0
    ) -> (h: LinkHarness, read: RequestID, cancel: RequestID, key: MessageKey) {
        var h = readyMobi()
        let message: any Message = probe ? LoadStatusRequest() : CurrentBolusStatusRequest()
        if probe { h.advance(by: 25) }  // a probe waits for the link to hold
        let read = h.submit(message)
        let readWrite = h.lastWrite!
        let cancel = h.submit(CancelBolusRequest(bolusId: 7)!, allowing: .delivery)
        let cancelWrite = h.lastWrite!
        #expect(cancelWrite.opCode == CancelBolusRequest.props.opCode)
        h.notify(ErrorResponse(cargo: [type(of: message).props.opCode, code]), txId: readWrite.txId)
        h.advance(by: gap)
        h.notify(
            ControlError(cargo: [CancelBolusRequest.props.opCode, 7]), txId: cancelWrite.txId, signedAt: Self.pumpTime)
        return (h, read, cancel, MessageKey(message))
    }

    func recorded(_ h: LinkHarness, _ key: MessageKey) -> [SupportEvidence.Result] {
        h.state.support.recorded[LinkHarness.p2Unit]?[key]?.map(\.result) ?? []
    }

    /// BAD_OPCODE on the read, then the cancel's op-77, then a drop: the read is recorded unsupported from
    /// the drop, and the drop is its answer, so it isn't counted.
    @Test func aDropAnswersAnOverlappedBadOpcode() {
        var (h, read, cancel, key) = overlap(code: 6)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(recorded(h, key) == [.unsupported])
        #expect(h.state.telemetry.spans.last?.reason == .afterUnsupportedRequest(key, errorCode: 6))
        #expect(h.state.ladder.flaps == 0)
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [key.opCode, 6])))
        #expect(h.results[cancel] == .pumpError(ErrorResponse(cargo: [CancelBolusRequest.props.opCode, 7])))
    }

    /// An undefined code on a probe, then the cancel's op-77, then a drop: the probe gets its strike.
    @Test func aDropAnswersAnOverlappedProbesUndefinedError() {
        var (h, read, _, key) = overlap(code: 0, probe: true)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(recorded(h, key) == [.droppedAfterError])
        #expect(h.state.telemetry.spans.last?.reason == .afterUnsupportedRequest(key, errorCode: 0))
        #expect(h.state.ladder.flaps == 0)
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [key.opCode, 0])))
    }

    /// An undefined code on a read on record, then the cancel's op-77, then a drop: the drop counts toward
    /// the read sitting out on this pump, as it would alone.
    @Test func aDropAnswersAnOverlappedUndefinedError() {
        var (h, read, _, key) = overlap(code: 0)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.state.undefinedErrorDrops[key] == 1)
        #expect(recorded(h, key).isEmpty)
        // Neither says the command is missing: the span names the latest.
        #expect(
            h.state.telemetry.spans.last?.reason
                == .afterErrorReply(MessageKey(CancelBolusRequest.self), errorCode: 7))
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [key.opCode, 0])))
    }

    /// A transient code on the read, then the cancel's op-77, then a drop: nothing is recorded, the read
    /// gets its error rather than a retry, and the drop counts.
    @Test func aDropAnswersAnOverlappedTransientError() {
        var (h, read, _, key) = overlap(code: 2)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(recorded(h, key).isEmpty)
        #expect(h.state.undefinedErrorDrops[key] == nil)
        // Neither says the command is missing: the span names the latest.
        #expect(
            h.state.telemetry.spans.last?.reason
                == .afterErrorReply(MessageKey(CancelBolusRequest.self), errorCode: 7))
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [key.opCode, 2])))
        #expect(h.writes(of: CurrentBolusStatusRequest.self) == 1)
        #expect(h.state.ladder.flaps == 1)
    }

    /// The read's own window passed before the drop, while the cancel's hadn't: the link stayed up through
    /// the read's, so the read is classified as such, and the drop answers only the cancel.
    @Test func aDropAfterAnOverlappedOp77sOwnWindowAnswersOnlyTheLaterOne() {
        var (h, read, _, key) = overlap(code: 0, gap: 0.6)
        h.advance(by: 0.6)
        h.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(h.state.undefinedErrorDrops[key] == nil)
        #expect(
            h.state.telemetry.spans.last?.reason
                == .afterErrorReply(MessageKey(CancelBolusRequest.self), errorCode: 7))
        // Its retry was queued with the link up, then lost with it: it reports the pump's answer.
        #expect(h.results[read] == .pumpError(ErrorResponse(cargo: [key.opCode, 0])))

        var (bad, _, _, badKey) = overlap(code: 6, gap: 0.6)
        bad.advance(by: 0.6)
        bad.apply(.disconnected(peripheralID: Self.id, drop))
        #expect(recorded(bad, badKey) == [.unsupported])  // BAD_OPCODE alone says so
        #expect(bad.state.ladder.flaps == 1)
    }

    // MARK: Op 116

    /// A Mobi's own op-116 read, the snooze settings, is sent to a Mobi (untested there, so once the link
    /// holds), and its reply comes back as the snooze settings, not pumpX2's G7 code. A t:slim never gets it,
    /// and a pump whose model isn't known waits for the model.
    @Test func theMobisSnoozeReadGoesToAMobiOnly() {
        var mobi = readyMobi()
        let id = mobi.submit(SnoozeSettingsRequest())
        mobi.advance(by: mobi.state.holdWindow + 1)
        #expect(mobi.writes(of: SnoozeSettingsRequest.self) == 1)
        mobi.reply(GetSavedG7PairingCodeResponse(cargo: [1, 20]))
        guard case .reply(let reply) = mobi.results[id], let snooze = reply.message as? SnoozeSettingsResponse else {
            Issue.record("expected the snooze settings: \(String(describing: mobi.results[id]))")
            return
        }
        #expect(snooze.enabled && snooze.minutes == 20)

        var tslim = readyTslim()
        let refused = tslim.submit(SnoozeSettingsRequest())
        #expect(tslim.results[refused] == .notSent(.unsupported))

        var unknown = LinkHarness()
        unknown.makeReady(model: nil, name: nil)
        let waiting = unknown.submit(SnoozeSettingsRequest())
        #expect(unknown.results[waiting] == .notSent(.identityUnknown))
    }

    @Test func theMobiPolicyRefusesOnlyTheOtherMeaningOfOp116() {
        #expect(ModelLinkPolicy.mobi.refuses(GetSavedG7PairingCodeRequest()))
        #expect(!ModelLinkPolicy.mobi.refuses(SnoozeSettingsRequest()))
        #expect(!ModelLinkPolicy.tslim.refuses(GetSavedG7PairingCodeRequest()))
    }

    /// Op 116 means something else on a Mobi, so the Mobi's policy refuses it; a t:slim and a pump whose
    /// model isn't known get it as before.
    @Test func op116IsRefusedOnlyToAKnownMobi() {
        var mobi = readyMobi()
        let refused = mobi.submit(GetSavedG7PairingCodeRequest())
        #expect(mobi.results[refused] == .notSent(.unsupported))
        #expect(mobi.writes(of: GetSavedG7PairingCodeRequest.self) == 0)

        var unknown = LinkHarness()
        unknown.makeReady(model: nil, name: nil)
        unknown.advance(by: 15)
        let sent = unknown.submit(GetSavedG7PairingCodeRequest())
        #expect(unknown.results[sent] == nil)
        #expect(unknown.writes(of: GetSavedG7PairingCodeRequest.self) == 1)

        var tslim = readyTslim()
        tslim.advance(by: 15)
        _ = tslim.submit(GetSavedG7PairingCodeRequest())
        #expect(tslim.writes(of: GetSavedG7PairingCodeRequest.self) == 1)
    }

    // MARK: Signed writes

    @Test func aMobiGetsOnlyItsSignedWrites() {
        var h = readyMobi()
        let temp = h.submit(AdditionalBolusRequest(), allowing: .delivery)
        #expect(h.results[temp] == .notSent(.signedWriteNotAllowed))
        _ = h.submit(InitiateBolusRequest(), allowing: .delivery)
        #expect(h.writes(of: InitiateBolusRequest.self) == 1)
    }

    /// Each Mobi management write goes out at its own risk and no lower: a call that grants one class less
    /// is refused before a byte is built, and the write is sent once at its own class.
    @Test func aMobiSendsEachManagementWriteAtItsOwnRisk() throws {
        let writes: [any Message] = [
            ChangeTimeDateRequest(tandemEpochTime: 540_612_400), StartDexcomG6SensorSessionRequest(sensorCode: 9311)!,
            StopDexcomCGMSensorSessionRequest(), SetDexcomG7PairingCodeRequest(pairingCode: 3546)!,
            SetG6TransmitterIdRequest(txId: "8L459R"), SuspendPumpingRequest(), ResumePumpingRequest(),
            EnterChangeCartridgeModeRequest(), ExitChangeCartridgeModeRequest(), EnterFillTubingModeRequest(),
            ExitFillTubingModeRequest(), try FillCannulaRequest(primeSize: 300), DisconnectPumpRequest()
        ]
        for message in writes {
            let risk = message.operationRisk
            let below = try #require(OperationRisk(rawValue: risk.rawValue - 1))
            var h = readyMobi()
            let blocked = h.submit(message, allowing: below)
            #expect(h.results[blocked] == .notSent(.writeBlocked(risk)), "\(type(of: message))")
            let sent = h.submit(message, allowing: risk)
            #expect(h.results[sent] == nil, "\(type(of: message))")
            #expect(
                h.writes.filter { $0.characteristic == .control && $0.opCode == message.props.opCode }.count == 1,
                "\(type(of: message))")
        }
    }

    /// The t:slim's table is unchanged: none of the Mobi's management writes reaches a t:slim, whatever the
    /// grant, and a pump whose model isn't known yet gets none either.
    @Test func noMobiManagementWriteReachesATslimOrAnUnknownPump() throws {
        let writes: [any Message] = [
            ChangeTimeDateRequest(tandemEpochTime: 1), SuspendPumpingRequest(), ResumePumpingRequest(),
            try FillCannulaRequest(primeSize: 300), EnterChangeCartridgeModeRequest(), DisconnectPumpRequest(),
            StartDexcomG6SensorSessionRequest(sensorCode: 9311)!, SetG6TransmitterIdRequest(txId: "8L459R")
        ]
        for message in writes {
            var tslim = readyTslim()
            let id = tslim.submit(message, allowing: .delivery)
            #expect(tslim.results[id] == .notSent(.signedWriteNotAllowed), "\(type(of: message))")
            #expect(tslim.writes.filter { $0.characteristic == .control && $0.opCode == message.props.opCode }.isEmpty)

            var unknown = LinkHarness.withMobi()
            unknown.makeReady(model: nil, name: nil)
            let refused = unknown.submit(message, allowing: .delivery)
            #expect(unknown.results[refused] == .notSent(.signedWriteNotAllowed), "\(type(of: message))")
        }
    }

    /// Find My Pump is an untested write on a Mobi: it waits for the link to hold, then goes at a benign
    /// grant. A t:slim never gets it.
    @Test func findMyPumpGoesToAMobiOnceTheLinkHolds() {
        var h = readyMobi()
        let blocked = h.submit(FindMyPumpRequest(), allowing: .read)
        #expect(h.results[blocked] == .notSent(.writeBlocked(.benign)))
        let id = h.submit(FindMyPumpRequest(), allowing: .benign)
        #expect(h.writes(of: FindMyPumpRequest.self) == 0)
        h.advance(by: h.state.holdWindow + 1)
        #expect(h.results[id] == nil)
        #expect(h.writes(of: FindMyPumpRequest.self) == 1)

        var tslim = readyTslim()
        let refused = tslim.submit(FindMyPumpRequest(), allowing: .benign)
        #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed))
    }

    /// A malfunction acknowledgement goes to a Mobi at a benign grant, at once (DismissNotification is on a
    /// Mobi's record); a t:slim never gets one, whatever the grant.
    @Test func aMalfunctionAcknowledgementGoesToAMobiOnly() throws {
        let ack = try #require(DismissNotificationRequest(malfunctionId: 9))
        var mobi = readyMobi()
        let blocked = mobi.submit(ack, allowing: .read)
        #expect(mobi.results[blocked] == .notSent(.writeBlocked(.benign)))
        let sent = mobi.submit(ack, allowing: .benign)
        #expect(mobi.results[sent] == nil)
        #expect(mobi.writes(of: DismissNotificationRequest.self) == 1)

        var tslim = readyTslim()
        let refused = tslim.submit(ack, allowing: .delivery)
        #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed))
        #expect(tslim.writes(of: DismissNotificationRequest.self) == 0)
        _ = tslim.submit(DismissNotificationRequest(kind: .alarm, notificationId: 9)!, allowing: .benign)
        tslim.advance(by: tslim.state.holdWindow + 1)  // untested on this t:slim, so it waits for the hold
        #expect(tslim.writes(of: DismissNotificationRequest.self) == 1, "the other kinds still go to a t:slim")
    }

    /// A Mobi refusing a malfunction acknowledgement answers that request only: however often it does, and
    /// whatever the code, DismissNotification's other kinds, which a Mobi is on record taking, still go out.
    @Test func aRefusedMalfunctionAcknowledgementNeverBenchesTheOtherKinds() throws {
        var h = readyMobi()
        for code: UInt8 in [0, 0, 0, 6] {
            let ack = h.submit(try #require(DismissNotificationRequest(malfunctionId: 9)), allowing: .benign)
            h.replyError(code: code, request: DismissNotificationRequest.props.opCode, signedAt: Self.pumpTime)
            h.advance(by: 2)
            guard case .pumpError(let error) = h.results[ack] else {
                Issue.record("expected the op-77 as its answer: \(String(describing: h.results[ack]))")
                return
            }
            #expect(error.errorCodeId == Int(code))
        }
        #expect(h.state.sittingOut.isEmpty && h.state.connection?.sittingOut.isEmpty == true)
        let before = h.writes(of: DismissNotificationRequest.self)
        let alarm = h.submit(DismissNotificationRequest(kind: .alarm, notificationId: 5)!, allowing: .benign)
        #expect(h.results[alarm] == nil)
        #expect(h.writes(of: DismissNotificationRequest.self) == before + 1)
    }

    /// A Mobi has no screen to stop insulin from: a refused suspend never stops the next one going out, and a t:slim is
    /// still never sent one.
    @Test func aRefusedSuspendNeverStopsTheNextOne() {
        var h = readyMobi()
        for (index, code) in ([0, 0, 0, 6, 6] as [UInt8]).enumerated() {
            let suspend = h.submit(SuspendPumpingRequest(), allowing: .delivery)
            #expect(h.writes(of: SuspendPumpingRequest.self) == index + 1)
            h.replyError(code: code, request: SuspendPumpingRequest.props.opCode, signedAt: Self.pumpTime)
            h.advance(by: 2)
            #expect(
                h.results[suspend] == .pumpError(ErrorResponse(cargo: [SuspendPumpingRequest.props.opCode, code])))
        }
        #expect(h.state.sittingOut.isEmpty)

        var tslim = readyTslim()
        let refused = tslim.submit(SuspendPumpingRequest(), allowing: .delivery)
        #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed))
    }

    /// The kind is checked in the bytes: a cargo edited to kind 4, a kind-4 id past 25, an extra action, or an
    /// unknown kind never reaches a t:slim, and only a well-formed acknowledgement reaches a Mobi.
    @Test func theDismissKindIsCheckedInTheBytes() {
        var edited = DismissNotificationRequest(kind: .alert, notificationId: 9)!
        edited.cargo[4] = 4
        var tslim = readyTslim()
        let refused = tslim.submit(edited, allowing: .benign)
        #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed))

        for bad in [
            DismissNotificationRequest(kind: .malfunction, notificationId: 30)!,
            DismissNotificationRequest(kind: .malfunction, notificationId: 9, executeExtraAction: true)!
        ] {
            var mobi = readyMobi()
            let id = mobi.submit(bad, allowing: .benign)
            #expect(mobi.results[id] == .notSent(.signedWriteNotAllowed))
        }
        var unknownKind = DismissNotificationRequest(kind: .alert, notificationId: 9)!
        unknownKind.cargo[4] = 5
        var mobi = readyMobi()
        let id = mobi.submit(unknownKind, allowing: .benign)
        #expect(mobi.results[id] == .notSent(.signedWriteNotAllowed))
    }

    /// PrimeTubingSuspend is an untested Mobi write: it needs a `.delivery` grant, waits for the link to hold,
    /// and a t:slim never gets it.
    @Test func primeTubingSuspendGoesToAMobiAtADeliveryGrant() {
        var mobi = readyMobi()
        let blocked = mobi.submit(PrimeTubingSuspendRequest(), allowing: .settings)
        #expect(mobi.results[blocked] == .notSent(.writeBlocked(.delivery)))
        let id = mobi.submit(PrimeTubingSuspendRequest(), allowing: .delivery)
        #expect(mobi.writes(of: PrimeTubingSuspendRequest.self) == 0)
        mobi.advance(by: mobi.state.holdWindow + 1)
        #expect(mobi.results[id] == nil)
        #expect(mobi.writes(of: PrimeTubingSuspendRequest.self) == 1)

        var tslim = readyTslim()
        let refused = tslim.submit(PrimeTubingSuspendRequest(), allowing: .delivery)
        #expect(tslim.results[refused] == .notSent(.signedWriteNotAllowed))
    }

    // MARK: The clock

    func isReply(_ result: RequestResult?) -> Bool {
        if case .reply = result { return true }
        return false
    }

    /// The pump answers a clock change from the clock it set (a recorded capture). That reply is fresh, and
    /// so is every signed reply after it: the link follows the new clock, so a time zone change doesn't
    /// leave every later outcome, a bolus's included, unknown.
    @Test func aClockChangeMovesTheClockTheRepliesAreCheckedAgainst() {
        var h = readyMobi()
        let later = Self.pumpTime + 3 * 3600
        let change = h.submit(ChangeTimeDateRequest(tandemEpochTime: later), allowing: .settings)
        h.advance(by: 1)
        h.reply(ChangeTimeDateResponse(cargo: [0]), signedAt: later + 1)
        #expect(isReply(h.results[change]), "\(String(describing: h.results[change]))")
        #expect(h.state.connection?.clock?.pumpTime == later + 1)

        let bolus = h.submit(
            InitiateBolusRequest(totalVolume: 50, bolusID: 7, bolusTypeBitmask: 8), allowing: .delivery)
        h.advance(by: 2)
        h.reply(InitiateBolusResponse(cargo: [0, 7, 0, 0, 0, 0]), signedAt: later + 3)
        #expect(isReply(h.results[bolus]), "\(String(describing: h.results[bolus]))")

        // Back the other way: three hours earlier is fresh from the time asked for too.
        let earlier = later - 3 * 3600
        let back = h.submit(ChangeTimeDateRequest(tandemEpochTime: earlier), allowing: .settings)
        h.reply(ChangeTimeDateResponse(cargo: [0]), signedAt: earlier)
        #expect(isReply(h.results[back]))
        #expect(h.state.connection?.clock?.pumpTime == earlier)
    }

    /// A refused clock change leaves the clock where it was, and a reply whose time is neither the old clock
    /// nor the one asked for is still stale.
    @Test func aRefusedOrStrayClockReplyLeavesTheClock() {
        var h = readyMobi()
        let later = Self.pumpTime + 3 * 3600
        let refused = h.submit(ChangeTimeDateRequest(tandemEpochTime: later), allowing: .settings)
        let pumpNow = UInt32(h.state.connection?.clock?.estimate(at: h.now) ?? 0)
        h.reply(ChangeTimeDateResponse(cargo: [1]), signedAt: pumpNow)
        #expect(isReply(h.results[refused]))
        #expect(h.state.connection?.clock?.pumpTime == Self.pumpTime)

        let stray = h.submit(ChangeTimeDateRequest(tandemEpochTime: later), allowing: .settings)
        h.reply(ChangeTimeDateResponse(cargo: [0]), signedAt: later + 3600)
        #expect(h.results[stray] == .unknown(.staleSignedReply))
        #expect(h.state.connection?.clock?.pumpTime == Self.pumpTime)
    }

    /// An unverified reply's time can't be trusted, so the clock follows the time asked for.
    @Test func anUnverifiedClockReplyFollowsTheTimeAskedFor() {
        var h = readyMobi()
        let later = Self.pumpTime + 3 * 3600
        let change = h.submit(ChangeTimeDateRequest(tandemEpochTime: later), allowing: .settings)
        unverified(&h, ChangeTimeDateResponse(cargo: [0]))
        guard case .reply(let reply) = h.results[change] else {
            Issue.record("expected a reply: \(String(describing: h.results[change]))")
            return
        }
        #expect(reply.unverifiedSignature)
        #expect(h.state.connection?.clock?.pumpTime == later)
    }

    /// A Mobi's bolus writes are on record, so none waits for the link to hold as an untested write would.
    @Test func aMobisRecordedWritesGoOutBeforeTheLinkHolds() {
        var h = readyMobi()
        #expect(h.state.connection?.heldAt == nil)
        _ = h.submit(BolusPermissionRequest(), allowing: .delivery)
        #expect(h.writes(of: BolusPermissionRequest.self) == 1)
    }
}

/// A BolusPermission reply with no trailer: anyone on the link could write it.
struct UnsignedPermissionReply: Message {
    static let props = MessageProps(opCode: 163, size: 6, type: .response, characteristic: .control)
    var cargo: [UInt8]
    init() { cargo = [] }
    init(cargo: [UInt8]) { self.cargo = cargo }
    mutating func parse(_ raw: [UInt8]) { cargo = raw }
}
