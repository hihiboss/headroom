import Foundation
import Usage

let input = FileHandle.standardInput.readDataToEndOfFile()
try? ClaudeLink().save(input)
if CommandLine.arguments.contains("--forward") {
    FileHandle.standardOutput.write(input)
} else if let limit = Quota.claude(input).first {
    print("Headroom · \(limit.label) \(limit.display) 남음")
}
