import Foundation

private let logFile: FileHandle? = {
    let path = "/tmp/mygrammarly.log"
    FileManager.default.createFile(atPath: path, contents: nil)
    return FileHandle(forWritingAtPath: path)
}()

func debugLog(_ msg: String) {
    let line = "\(Date()): \(msg)\n"
    logFile?.seekToEndOfFile()
    logFile?.write(Data(line.utf8))
}
