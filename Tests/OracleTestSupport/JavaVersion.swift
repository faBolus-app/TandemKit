import Foundation

/// Whether an installed Java can run the pumpx2 oracle. Shared by the two test targets that start it.
public enum JavaVersion {
    /// `cliparser.jar`'s `Main.class` is class-file major 58 (Java 14); a JDK below 21 cannot load it. A
    /// present-but-too-old JVM must read as unavailable, never as a byte-parity or pairing mismatch.
    public static let minimumMajor = 21

    /// The major version in `java -version` text. Handles the legacy `"1.8.0_x"` shape (-> 8) as well as
    /// modern `"21.0.12.1"` (-> 21).
    public static func parseMajor(from output: String) -> Int? {
        guard let openQuote = output.firstIndex(of: "\""),
            let closeQuote = output[output.index(after: openQuote)...].firstIndex(of: "\"")
        else { return nil }
        let versionToken = output[output.index(after: openQuote)..<closeQuote]
        let components = versionToken.split(separator: ".")
        guard let first = components.first, let firstNum = Int(first) else { return nil }
        if firstNum == 1, components.count >= 2, let second = Int(components[1]) {
            return second
        }
        return firstNum
    }

    public static func isSupported(major: Int) -> Bool { major >= minimumMajor }

    #if os(macOS)
    /// The major version of the `java` at `path`. Any spawn or parse failure is `nil`, so it fails closed.
    public static func major(ofJavaAt path: String) -> Int? {
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = ["-version"]
        let errPipe = Pipe()
        proc.standardOutput = Pipe()
        proc.standardError = errPipe
        do {
            try proc.run()
        } catch {
            return nil
        }
        // `java -version` writes to stderr, not stdout.
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { return nil }
        return parseMajor(from: String(decoding: errData, as: UTF8.self))
    }
    #endif
}
