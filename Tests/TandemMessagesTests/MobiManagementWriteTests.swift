import Foundation
import Testing
@testable import TandemMessages

/// The Mobi's management writes and the extended bolus against the requests a real Mobi is on record
/// accepting. The captures are pumpX2's (MIT): Tandem's Mobi app sending each request, and the Mobi's
/// status-0 reply. The extended bolus and its cancel are also in jwoglom/TandemKit's tests (MIT), which record
/// them as captured from a Mobi.
///
/// A capture's HMAC was made with that phone's pairing key, which isn't known, so it can't be rebuilt: each
/// test builds our packets at the capture's txId and signed stamp and compares every byte before the HMAC
/// (header, opcode, length, cargo; the stamp is the capture's own) and how the frame splits into packets. The HMAC and the framing
/// around it are proved against the oracle in `OracleParityTests` and below.
@Suite struct MobiManagementWriteTests {
    /// The capture's frame: each packet's two-byte header dropped, the packets joined.
    private func frame(_ packets: [String]) throws -> [UInt8] {
        try packets.flatMap { Array(try Hex.decode($0).dropFirst(2)) }
    }

    /// Our packets for `message` at the capture's txId and stamp against the capture: the same frame up to
    /// the 20-byte HMAC and the 2-byte CRC, and the same packet headers when ours is split the way Tandem's
    /// app splits a write, into 18-byte chunks. TandemKit, like pumpX2, sends control writes in 40-byte
    /// chunks; a real Mobi took those from a third-party iOS app whose driver splits them the same way.
    private func expectMatchesCapture(
        _ message: some Message, _ captured: [String], sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let capturedPackets = try captured.map { try Hex.decode($0) }
        let capturedFrame = try frame(captured)
        let txId = capturedPackets[0][1]
        let cargoLength = Int(capturedFrame[2]) - 24
        try #require(cargoLength >= 0, sourceLocation: sourceLocation)
        let stamp = Bytes.readUint32(capturedFrame, 3 + cargoLength)
        let ours = try Packetize.packetize(
            message, authenticationKey: Array("not the capture's key".utf8), txId: txId,
            pumpTimeSinceReset: stamp, actionsAffectingInsulinDeliveryEnabled: true, maxChunkSize: 18
        ).map { $0.build() }
        #expect(ours.count == capturedPackets.count, sourceLocation: sourceLocation)
        #expect(
            ours.map { Array($0.prefix(2)) } == capturedPackets.map { Array($0.prefix(2)) },
            sourceLocation: sourceLocation)
        let ourFrame = ours.flatMap { $0.dropFirst(2) }
        #expect(ourFrame.count == capturedFrame.count, sourceLocation: sourceLocation)
        #expect(Array(ourFrame.dropLast(22)) == Array(capturedFrame.dropLast(22)), sourceLocation: sourceLocation)
        #expect(Array(capturedFrame[3..<(3 + cargoLength)]) == message.cargo, sourceLocation: sourceLocation)
    }

    // MARK: Requests captured from Tandem's Mobi app

    /// 0.5 U, half now and half over 2 h (pumpX2 `testInitiateBolusRequest_Mobi_Extended`, 2024-03-28; also
    /// jwoglom/TandemKit's `testInitiateBolusRequest_Mobi_Extended`). The now part is `totalVolume`, the later
    /// part `extendedVolume`.
    static let extendedHalfNow = [
        "030d9e0d3dfa000000f50100000c000000000000", "020d00000000aa00fa0a0000fa000000201c0000",
        "010d00000000b4968b1eae36a1f4be8a1069db07", "000d5f7074e1705b443ff533986f"
    ]

    /// 2 U, all of it over 8 h (pumpX2 `testInitiateBolusRequest_Mobi_Extended8h`, 2025-03-25).
    static let extendedAllLater = [
        "03209e203d00000000f80000000c000000000000", "022000000000000000000000d007000080700000",
        "01200000000069aa68202a42881bcc24a6b54774", "0020ec4553e43b3837351e0961fc"
    ]

    static func extendedHalfNowRequest() throws -> InitiateBolusRequest {
        try InitiateBolusRequest(
            validating: 250, bolusID: 501, bolusTypeBitmask: 12, bolusBG: 170, bolusIOB: 2810,
            extendedVolume: 250, extendedSeconds: 7200)
    }

    static func extendedAllLaterRequest() throws -> InitiateBolusRequest {
        try InitiateBolusRequest(
            validating: 0, bolusID: 248, bolusTypeBitmask: 12, extendedVolume: 2000, extendedSeconds: 28800)
    }

    @Test func extendedBolusesMatchTheMobiCaptures() throws {
        let halfNow = try Self.extendedHalfNowRequest()
        #expect(halfNow.bolusTypeBitmask & InitiateBolusRequest.bitExtended != 0)
        try expectMatchesCapture(halfNow, Self.extendedHalfNow)
        try expectMatchesCapture(try Self.extendedAllLaterRequest(), Self.extendedAllLater)
    }

    /// The pump clock: the cargo is seconds since 2008, five hours and 22 s behind the request's stamp (the
    /// phone's UTC in Tandem's app), as pump-local time would be (pumpX2 `testChangeTimeDateRequest_raw`).
    @Test func changeTimeDateMatchesTheMobiCapture() throws {
        let captured = ["0143d6431c30173920965d39207d921e9438912a", "0043998f1154a96aa50bda699dfde690a9"]
        try expectMatchesCapture(ChangeTimeDateRequest(tandemEpochTime: 540_612_400), captured)
        let stamp = Bytes.readUint32(try frame(captured), 7)
        #expect(stamp - 540_612_400 == 5 * 3600 + 22)
    }

    @Test func dexcomSessionWritesMatchTheMobiCaptures() throws {
        try expectMatchesCapture(
            StartDexcomG6SensorSessionRequest(sensorCode: 9311)!,
            ["012eb22e1a5f24210af31f6806b4cc57d79bb047", "002e5f4261e734aaa05941d57f7901"])
        // Stopping a G6 session and a G7 session: the same empty write.
        try expectMatchesCapture(
            StopDexcomCGMSensorSessionRequest(),
            ["015ab45a18810df31fafbfcb967e2fa032a42788", "005a3bfb226afd6e404f933dd7"])
        try expectMatchesCapture(
            StopDexcomCGMSensorSessionRequest(),
            ["01ecb4ec1892cf5a2085735db9a25e5ae65bf61d", "00ece4eb695f3d2116251ef498"])
        // A G7 join: the code as a u16 and six zeros, no serial.
        try expectMatchesCapture(
            SetDexcomG7PairingCodeRequest(pairingCode: 3546)!,
            ["02f9fcf920da0d000000000000e68cfd1fc0e13b", "01f9ff4ae4968d2f256e803caa2487aeea5e8e20", "00f9f8"])
        try expectMatchesCapture(
            SetG6TransmitterIdRequest(txId: "8L459R"),
            [
                "0221b02128384c34353952000000000000000000", "012100da09f31f74a5fbd08dc7fc210ddd3cb101",
                "00218f1dc87134edb724ae"
            ])
    }

    @Test func suspendAndResumeMatchTheMobiCaptures() throws {
        try expectMatchesCapture(
            SuspendPumpingRequest(), ["01659c651838eaee1f67bfcaf05f7c5e09412c65", "00651de503c71694d7e46bce00"])
        try expectMatchesCapture(
            ResumePumpingRequest(), ["013d9a3d1808eaee1ff9e90b186d391c9892ca8f", "003d7bc20e2a68cc7bc5c6fcce"])
    }

    @Test func cartridgeAndFillWritesMatchTheMobiCaptures() throws {
        try expectMatchesCapture(
            EnterChangeCartridgeModeRequest(),
            ["01369036181d142820db51e5fa626a7df87fc2cf", "003621097bdd2395333e5d7d63"])
        try expectMatchesCapture(
            ExitChangeCartridgeModeRequest(),
            ["0189928918e40e4120bd5bce64b42a9df62d8cae", "0089e8d1e8325cc6cacddc7790"])
        try expectMatchesCapture(
            EnterFillTubingModeRequest(), ["017a947a1851eaee1f5595738c382cc5dc5552a2", "007a4aa8482c322b5fd69805e8"])
        try expectMatchesCapture(
            ExitFillTubingModeRequest(), ["01919691181b0f4120ad6869443532522e06f02a", "0091687757e745d1f795a3295f"])
        try expectMatchesCapture(
            try FillCannulaRequest(primeSize: 300),
            ["016d986d1a2c010f152820b9273d0fb99c1241f1", "006db9da764426a0aa99bb708571f4"])
    }

    @Test func disconnectPumpMatchesTheMobiCapture() throws {
        try expectMatchesCapture(
            DisconnectPumpRequest(), ["01debede18da38f31f38413194c36c036e110c25", "00deff81b3f10f7af28dcfb8fc"])
    }

    /// Find My Pump (`PlaySoundRequest`, pumpX2 `testPlaySoundRequest`): empty cargo, signed. Its stamp is
    /// seven minutes before the Mobi DisconnectPump capture's.
    @Test func findMyPumpMatchesItsCapture() throws {
        let captured = ["01cef4ce182337f31f36da5eea5ed250773df9b0", "00ce91daca790983cb56d5fff1"]
        try expectMatchesCapture(FindMyPumpRequest(), captured)
        let disconnect = try frame(["01debede18da38f31f38413194c36c036e110c25", "00deff81b3f10f7af28dcfb8fc"])
        #expect(Bytes.readUint32(disconnect, 3) - Bytes.readUint32(try frame(captured), 3) == 439)
        let reply = try ResponseParser.parse(
            frame: Array(
                try Hex.decode("00cef5ce1900cef0f21fbf00d7c6462ba60db8d201b730849ce4458962818856").dropFirst(2)),
            characteristic: .control, verifySignature: false)
        #expect(reply.message is FindMyPumpResponse)
        #expect(reply.message.cargo.first == 0)
    }

    // MARK: The Mobi's replies

    /// Each write's status-0 reply from the Mobi (pumpX2's response captures). The HMAC is the phone's, so it
    /// isn't checked here; a live reply is checked under the link's own key.
    static let acceptedReplies: [(String, any Message.Type)] = [
        ("00659d651900e6a3ee1f4114c9f737f36d02bf6794cc45047602f27e1da5996a", SuspendPumpingResponse.self),
        ("003d9b3d1900b5a3ee1f16c41eadee9847ab861cd24604a11e4a68d0a7dd2abe", ResumePumpingResponse.self),
        ("0043d743190030173920f8632cafa89dbda3879449357f9242636693d60cf4fb", ChangeTimeDateResponse.self),
        ("002eb32e1900cbc3f21f0a67a11d39b6d34d4936e72c6cfb468c9a4b768c6115", StartDexcomG6SensorSessionResponse.self),
        ("005ab55a19002cc7f21f7fc48fc9d4bfe3feca73675911cca9f1b3a96caba40c", StopDexcomCGMSensorSessionResponse.self),
        ("00f9fdf91a00009346fd1f7a5eccab7fe004d6d23a4472643416ebd8b9fe8ff2bf", SetDexcomG7PairingCodeResponse.self),
        ("0021b121190085c3f21f51e3fabfa0a59cd348aed259b44201903b33d9bead20", SetG6TransmitterIdResponse.self),
        ("003691361900e2cd272051bfc76d9666fb6bbe8b89627199c182617b1f6fe440", EnterChangeCartridgeModeResponse.self),
        ("00899389190078c840201a521d880f1dfa4fd153a975571060d9098181614321", ExitChangeCartridgeModeResponse.self),
        ("007a957a1900fea3ee1fe559e33c9fdc97594748e9c9631ee2db4458683f3412", EnterFillTubingModeResponse.self),
        ("009197911900aec8402021f71d880600f40c8f92f96bbca87dbea12d73ad213b", ExitFillTubingModeResponse.self),
        ("006d996d1900d4ce2720d38b10afb8f57ab650c6682172ef1f0af1e8d4e59e0c", FillCannulaResponse.self),
        ("00debfde1900000000003fad35823cf021e2dad26d3f485cd5b4557dfe88ef21", DisconnectPumpResponse.self)
    ]

    @Test(arguments: acceptedReplies)
    func theMobiAcceptedEachWrite(hex: String, type: any Message.Type) throws {
        let parsed = try ResponseParser.parse(
            frame: Array(try Hex.decode(hex).dropFirst(2)), characteristic: .control, verifySignature: false)
        #expect(ObjectIdentifier(Swift.type(of: parsed.message)) == ObjectIdentifier(type))
        #expect(parsed.message.cargo.first == 0, "\(type): status \(String(describing: parsed.message.cargo.first))")
    }

    /// The Mobi's reply to Tandem's app cancelling the extended bolus 501 above: status 0, no error
    /// (jwoglom/TandemKit `testCancelBolusResponse_Mobi_extendedbolus`).
    @Test func theMobiCancelledTheExtendedBolus() throws {
        let parsed = try ResponseParser.parse(
            frame: Array(
                try Hex.decode("002da12d1d00f50100007b428b1e59cc3479f5c851559f897f196f9511a5916f7499ff65").dropFirst(2)),
            characteristic: .control, verifySignature: false)
        let reply = try #require(parsed.message as? CancelBolusResponse)
        #expect(reply.statusId == 0 && reply.reasonId == 0 && reply.bolusId == 501)
        #expect(reply.wasCancelled)
        #expect(CancelBolusRequest(bolusId: 501)!.cargo == [0xF5, 0x01, 0, 0])
    }
}

/// The same writes against the oracle: pumpX2 builds the bytes, or, where its reflection encoder can't pick a
/// constructor, decodes ours and checks their CRC and HMAC.
@Suite(.enabled(if: OracleRunner.isAvailable))
struct MobiManagementWriteOracleTests {
    private func swiftSignedPackets(_ message: some Message, txId: UInt8) throws -> [String] {
        try Packetize.packetize(
            message, authenticationKey: Array(OracleRunner.testPairingCode.utf8), txId: txId,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset, actionsAffectingInsulinDeliveryEnabled: true
        ).map { Hex.encode($0.build()) }
    }

    private func oracleSignedPackets(_ name: String, txId: UInt8, json: String) throws -> [String] {
        try OracleRunner.encode(
            txId: txId, messageName: name, json: json, pairingCode: OracleRunner.testPairingCode,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset
        ).packets
    }

    /// `cargo` as Java prints a byte array: signed values in braces.
    private func javaBytes(_ cargo: [UInt8]) -> String {
        "{" + cargo.map { String(Int8(bitPattern: $0)) }.joined(separator: ",") + "}"
    }

    /// Both captured extended boluses, built by pumpX2 from the same fields (its 11-argument constructor).
    @Test func extendedBolusesMatchTheOracle() throws {
        let cases: [(InitiateBolusRequest, String)] = [
            (try MobiManagementWriteTests.extendedHalfNowRequest(), "[250, 501, 12, 0, 0, 0, 170, 2810, 250, 7200, 0]"),
            (try MobiManagementWriteTests.extendedAllLaterRequest(), "[0, 248, 12, 0, 0, 0, 0, 0, 2000, 28800, 0]")
        ]
        for (request, json) in cases {
            let oracle = try oracleSignedPackets("InitiateBolusRequest", txId: 41, json: json)
            let swift = try swiftSignedPackets(request, txId: 41)
            #expect(swift == oracle, "\(json): swift=\(swift) oracle=\(oracle)")
        }
    }

    @Test func cancellingTheExtendedBolusMatchesTheOracle() throws {
        let oracle = try oracleSignedPackets("CancelBolusRequest", txId: 42, json: "[501]")
        #expect(try swiftSignedPackets(CancelBolusRequest(bolusId: 501)!, txId: 42) == oracle)
    }

    /// The captured codes, built by pumpX2.
    @Test func capturedDexcomCodesMatchTheOracle() throws {
        let g6 = try oracleSignedPackets("StartDexcomG6SensorSessionRequest", txId: 43, json: "[9311]")
        #expect(try swiftSignedPackets(StartDexcomG6SensorSessionRequest(sensorCode: 9311)!, txId: 43) == g6)
        let g7 = try oracleSignedPackets("SetDexcomG7PairingCodeRequest", txId: 44, json: "[3546]")
        #expect(try swiftSignedPackets(SetDexcomG7PairingCodeRequest(pairingCode: 3546)!, txId: 44) == g7)
    }

    /// ChangeTimeDate has three one-argument constructors, so the oracle's encoder picks one at random. The
    /// oracle decodes our bytes instead: a wrong CRC, HMAC, length or opcode fails the decode.
    @Test func changeTimeDateDecodesInTheOracle() throws {
        let request = ChangeTimeDateRequest(tandemEpochTime: 540_612_400)
        let decoded = try OracleRunner.parseRequest(
            packets: try swiftSignedPackets(request, txId: 45), pairingCode: OracleRunner.testPairingCode)
        #expect(decoded.hasPrefix("ChangeTimeDateRequest["), "\(decoded)")
        #expect(decoded.contains("tandemEpochTime=540612400"), "\(decoded)")
        #expect(decoded.contains("cargo=\(javaBytes(request.cargo))"), "\(decoded)")
    }

    /// SetG6TransmitterId's String constructor is unreliable in the oracle's encoder, so it decodes ours.
    @Test func setG6TransmitterIdDecodesInTheOracle() throws {
        let request = SetG6TransmitterIdRequest(txId: "8L459R")
        let decoded = try OracleRunner.parseRequest(
            packets: try swiftSignedPackets(request, txId: 46), pairingCode: OracleRunner.testPairingCode)
        #expect(decoded.hasPrefix("SetG6TransmitterIdRequest["), "\(decoded)")
        #expect(decoded.contains("8L459R"), "\(decoded)")
        #expect(decoded.contains("cargo=\(javaBytes(request.cargo))"), "\(decoded)")
    }

    /// The decode check fails closed: our bytes signed under another key don't decode.
    @Test func aWrongKeyFailsTheOracleDecode() throws {
        let packets = try Packetize.packetize(
            ChangeTimeDateRequest(tandemEpochTime: 540_612_400), authenticationKey: Array("another key 1234".utf8),
            txId: 47, pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset,
            actionsAffectingInsulinDeliveryEnabled: true
        ).map { Hex.encode($0.build()) }
        let decoded = try OracleRunner.parseRequest(packets: packets, pairingCode: OracleRunner.testPairingCode)
        #expect(!decoded.hasPrefix("ChangeTimeDateRequest["), "\(decoded)")
    }
}
