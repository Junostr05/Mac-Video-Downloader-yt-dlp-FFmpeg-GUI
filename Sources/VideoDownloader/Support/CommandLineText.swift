import Foundation

enum CommandLineText {
    static func split(_ text: String) -> [String] {
        var tokens: [String] = [], current = ""
        var quote: Character?
        var escaped = false, started = false
        for character in text {
            if escaped {
                current.append(character); escaped = false
            } else if character == "\\" && quote != "'" {
                escaped = true; started = true
            } else if let open = quote {
                if character == open { quote = nil } else { current.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character; started = true
            } else if character.isWhitespace {
                if started { tokens.append(current); current = ""; started = false }
            } else {
                current.append(character); started = true
            }
        }
        if started { tokens.append(current) }
        return tokens
    }

    static func quote(_ argument: String) -> String {
        let safe = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./=:,+@")
        if !argument.isEmpty, argument.unicodeScalars.allSatisfy(safe.contains) { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func join(_ arguments: [String]) -> String {
        arguments.map(quote).joined(separator: " ")
    }
}
