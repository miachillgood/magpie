import Foundation

nonisolated struct ExpressionSuggestion: Codable, Sendable {
    var phrase: String
    var meaning: String
    var example: String
    var translation: String
    var note: String
    var scene: String = ""
}

nonisolated struct ExpressionSuggestions: Codable, Sendable {
    var items: [ExpressionSuggestion]
    var notice: String
}
