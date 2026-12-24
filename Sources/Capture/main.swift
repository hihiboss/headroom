import Foundation
import Usage

let input = FileHandle.standardInput.readDataToEndOfFile()
let limits = Quota.claude(input)
try? ClaudeLink().save(limits: limits)
if CommandLine.arguments.contains("--forward") {
    FileHandle.standardOutput.write(input)
} else if let limit = limits.first {
    print("Headroom · \(limit.label) \(limit.display) 남음")
}
