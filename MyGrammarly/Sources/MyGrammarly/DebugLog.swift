import Foundation

#if DEBUG
private let debugLoggingEnabled = true
#else
private let debugLoggingEnabled = false
#endif

private let logFile: FileHandle? = {
    guard debugLoggingEnabled else { return nil }
    let path = "/tmp/mygrammarly.log"
    FileManager.default.createFile(atPath: path, contents: nil)
    return FileHandle(forWritingAtPath: path)
}()

func debugLog(_ msg: String) {
    guard debugLoggingEnabled else { return }
    let line = "\(Date()): \(msg)\n"
    logFile?.seekToEndOfFile()
    logFile?.write(Data(line.utf8))
}
