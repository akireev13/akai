import Foundation

enum SpeechText {
    static func plain(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
        result = result
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("📎") }
            .joined(separator: "\n")
        result = result.replacingOccurrences(of: "!?\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "(?m)^#{1,6}\\s*|^>\\s*|^\\s*[-*+]\\s+|^\\s*\\d+\\.\\s+", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\*\\*|__|`", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
