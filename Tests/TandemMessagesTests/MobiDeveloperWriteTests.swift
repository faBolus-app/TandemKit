import Testing
@testable import TandemMessages

/// Tandem's Mobi app's developer-menu writes: their bytes in the form the app sends them, and the table that
/// refuses them everywhere unless a DEBUG build turns them on for a Mobi.
@Suite struct MobiDeveloperWriteTests {
    static let serial: UInt32 = 1_234_567

    static let writes: [any Message] = [
        FactoryResetBRequest(serialNumber: serial), ActivateShelfModeRequest(),
        SendTipsControlGenericTestRequest(param1: 1, param2: 50, param3: 10, param4: 0, param5: 0, param6: 0),
        CreateHistoryLogRequest(numberOfLogs: 322_432)
    ]

    private func allowed(_ message: any Message, on model: PumpModel?) -> Bool {
        SupportMatrix.isAllowedSignedWrite(message, on: model)
    }

    private func allowedOnAny(_ message: any Message) -> Bool {
        SupportMatrix.isAllowedSignedWrite(message, onAnyOf: PumpModel.allCases)
    }

    #if DEBUG
    private func allowed(_ message: any Message, on model: PumpModel?, developer: Bool) -> Bool {
        SupportMatrix.isAllowedSignedWrite(message, on: model, allowingDeveloperWrites: developer)
    }

    private func meets(_ message: any Message, _ api: ApiVersion?, _ serial: UInt32?) -> Bool {
        SupportMatrix.meetsDeveloperWriteChecks(message, apiVersion: api, serialNumber: serial)
    }
    #endif

    /// The cargo Tandem's app builds: FactoryResetB's key `3C 55 C3 AA`, the serial little-endian, shelf mode
    /// off; the IBC override's six uint32s (test 1, the percent, the delay); CreateHistoryLog's 322432.
    @Test func eachIsBuiltAsTandemsAppBuildsIt() {
        #expect(
            FactoryResetBRequest(serialNumber: Self.serial).cargo
                == [0x3C, 0x55, 0xC3, 0xAA, 0x87, 0xD6, 0x12, 0x00, 0x00])
        #expect(
            FactoryResetBRequest(serialNumber: Self.serial).cargo
                == FactoryResetBRequest(key: 0xAAC3553C, serialNumber: Self.serial, enableShelfMode: false).cargo)
        #expect(ActivateShelfModeRequest().cargo.isEmpty)
        #expect(
            SendTipsControlGenericTestRequest(param1: 1, param2: 50, param3: 10, param4: 0, param5: 0, param6: 0).cargo
                == [1, 0, 0, 0, 50, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        #expect(CreateHistoryLogRequest(numberOfLogs: 322_432).cargo == [0x80, 0xEB, 0x04, 0x00])
    }

    /// pumpX2's `CreateHistoryLogRequest`: opcode 126, 4 bytes, unsigned on current status, the count as a
    /// little-endian uint32 (`Bytes.toUint32`). pumpX2 leaves it out of its message table, so the oracle can't
    /// build it.
    @Test func createHistoryLogIsPumpX2sMessage() {
        let props = CreateHistoryLogRequest.props
        #expect(props.opCode == 126 && props.size == 4 && !props.signed && props.characteristic == .currentStatus)
        #expect(props.responseOpCode == 127)
        #expect(CreateHistoryLogRequest(numberOfLogs: 0x0102_0304).cargo == [4, 3, 2, 1])
    }

    /// Each takes a `.destructive` grant: the reset and shelf mode end the pump's use, the test command and
    /// the history fill can wipe or corrupt its history.
    @Test func eachIsDestructive() {
        for message in Self.writes {
            #expect(message.operationRisk == .destructive, "\(type(of: message))")
        }
    }

    /// None is on any model's table, and the table refuses each on every model, CreateHistoryLog (unsigned)
    /// included, which before went to any pump as a read.
    @Test func noModelGetsOneByDefault() {
        #expect(SupportMatrix.developerWrites.count == 4)
        for message in Self.writes {
            let key = MessageKey(message)
            #expect(SupportMatrix.developerWrites.contains(key))
            for model in PumpModel.allCases {
                #expect(SupportMatrix.allowedSignedWrites[model]?.contains(key) != true, "\(type(of: message))")
                #expect(!allowed(message, on: model), "\(type(of: message)) \(model)")
            }
            #expect(!allowed(message, on: nil))
            #expect(!allowedOnAny(message))
        }
    }

    #if DEBUG
    /// Turned on, each goes to a Mobi in Tandem's form, and to no t:slim and no pump of unknown model.
    @Test func turnedOnEachGoesToAMobiOnly() {
        for message in Self.writes {
            #expect(allowed(message, on: .mobi, developer: true), "\(type(of: message))")
            #expect(!allowed(message, on: .mobi, developer: false), "\(type(of: message))")
            #expect(!allowed(message, on: .tslim, developer: true), "\(type(of: message))")
            #expect(!allowed(message, on: nil, developer: true), "\(type(of: message))")
        }
        // The flag widens nothing else: a write on no table stays refused, and the Mobi's own still go.
        #expect(!SupportMatrix.isAllowedSignedWrite(AdditionalBolusRequest(), on: .mobi, allowingDeveloperWrites: true))
        #expect(SupportMatrix.isAllowedSignedWrite(InitiateBolusRequest(), on: .mobi, allowingDeveloperWrites: true))
        #expect(!SupportMatrix.isAllowedSignedWrite(FactoryResetRequest(), on: .mobi, allowingDeveloperWrites: true))
    }

    /// FactoryResetB goes only as Tandem's app sends it: its key, shelf mode off.
    @Test func factoryResetBMustBeInTandemsForm() {
        let otherKey = FactoryResetBRequest(key: 12345, serialNumber: Self.serial, enableShelfMode: false)
        let shelf = FactoryResetBRequest(
            key: FactoryResetBRequest.tandemKey, serialNumber: Self.serial, enableShelfMode: true)
        for message in [otherKey, shelf, FactoryResetBRequest()] {
            #expect(!SupportMatrix.isAllowedSignedWrite(message, on: .mobi, allowingDeveloperWrites: true))
        }
    }

    /// Tandem's checks on the connected pump: FactoryResetB at API 3.3 or later and with this pump's serial,
    /// ActivateShelfMode at 3.0 or later; an unknown version or serial fails.
    @Test func theChecksOnTheConnectedPump() {
        let reset = FactoryResetBRequest(serialNumber: Self.serial)
        let v3_3 = ApiVersion(major: 3, minor: 3)
        #expect(SupportMatrix.meetsDeveloperWriteChecks(reset, apiVersion: v3_3, serialNumber: Self.serial))
        #expect(SupportMatrix.meetsDeveloperWriteChecks(reset, apiVersion: .mobi_v3_8, serialNumber: Self.serial))
        #expect(!SupportMatrix.meetsDeveloperWriteChecks(reset, apiVersion: .v3_2, serialNumber: Self.serial))
        #expect(!SupportMatrix.meetsDeveloperWriteChecks(reset, apiVersion: nil, serialNumber: Self.serial))
        #expect(!SupportMatrix.meetsDeveloperWriteChecks(reset, apiVersion: .mobi_v3_8, serialNumber: Self.serial + 1))
        #expect(!SupportMatrix.meetsDeveloperWriteChecks(reset, apiVersion: .mobi_v3_8, serialNumber: nil))

        let shelf = ActivateShelfModeRequest()
        #expect(SupportMatrix.meetsDeveloperWriteChecks(shelf, apiVersion: .v3, serialNumber: nil))
        #expect(!SupportMatrix.meetsDeveloperWriteChecks(shelf, apiVersion: .v2_5, serialNumber: nil))
        #expect(!SupportMatrix.meetsDeveloperWriteChecks(shelf, apiVersion: nil, serialNumber: nil))

        // No floor of Tandem's for the other two; any other message passes.
        for message in Self.writes.dropFirst(2) {
            #expect(meets(message, nil, nil), "\(type(of: message))")
        }
        #expect(SupportMatrix.meetsDeveloperWriteChecks(InitiateBolusRequest(), apiVersion: nil, serialNumber: nil))
    }
    #endif
}

/// The signed developer writes in Tandem's form against the oracle: pumpX2 builds the same packets from the
/// same fields. CreateHistoryLog isn't in pumpX2's message table, so the oracle can't build it; its bytes are
/// checked against pumpX2's class directly (`createHistoryLogIsPumpX2sMessage`).
@Suite(.enabled(if: OracleRunner.isAvailable))
struct MobiDeveloperWriteOracleTests {
    private func signedPackets(_ message: some Message, txId: UInt8) throws -> [String] {
        try Packetize.packetize(
            message, authenticationKey: Array(OracleRunner.testPairingCode.utf8), txId: txId,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset, actionsAffectingInsulinDeliveryEnabled: true
        ).map { Hex.encode($0.build()) }
    }

    private func oracleSignedPackets(_ name: String, txId: UInt8, json: String = "{}") throws -> [String] {
        try OracleRunner.encode(
            txId: txId, messageName: name, json: json, pairingCode: OracleRunner.testPairingCode,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset
        ).packets
    }

    @Test func factoryResetBInTandemsFormMatchesTheOracle() throws {
        let oracle = try oracleSignedPackets("FactoryResetBRequest", txId: 90, json: "[2864928060, 1234567, false]")
        let swift = try signedPackets(FactoryResetBRequest(serialNumber: 1_234_567), txId: 90)
        #expect(swift == oracle, "swift=\(swift) oracle=\(oracle)")
    }

    @Test func activateShelfModeMatchesTheOracle() throws {
        let oracle = try oracleSignedPackets("ActivateShelfModeRequest", txId: 91)
        let swift = try signedPackets(ActivateShelfModeRequest(), txId: 91)
        #expect(swift == oracle, "swift=\(swift) oracle=\(oracle)")
    }

    @Test func theIbcOverrideMatchesTheOracle() throws {
        let oracle = try oracleSignedPackets(
            "SendTipsControlGenericTestRequest", txId: 92, json: "[1, 50, 10, 0, 0, 0]")
        let swift = try signedPackets(
            SendTipsControlGenericTestRequest(param1: 1, param2: 50, param3: 10, param4: 0, param5: 0, param6: 0),
            txId: 92)
        #expect(swift == oracle, "swift=\(swift) oracle=\(oracle)")
    }
}
