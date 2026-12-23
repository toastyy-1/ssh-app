import SwiftUI

/// A character key and its name for VoiceOver.
struct KeyBarSymbol: Identifiable {
    let text: String
    let name: LocalizedStringKey
    var id: String { text }

    static let common = [
        KeyBarSymbol(text: "/", name: "Slash"),
        KeyBarSymbol(text: "|", name: "Pipe"),
        KeyBarSymbol(text: "-", name: "Dash"),
        KeyBarSymbol(text: "~", name: "Tilde"),
    ]

    static let more = [
        KeyBarSymbol(text: ":", name: "Colon"),
        KeyBarSymbol(text: "\"", name: "Double quote"),
        KeyBarSymbol(text: "'", name: "Single quote"),
        KeyBarSymbol(text: "$", name: "Dollar"),
        KeyBarSymbol(text: "&", name: "Ampersand"),
        KeyBarSymbol(text: "*", name: "Asterisk"),
        KeyBarSymbol(text: "[", name: "Left square bracket"),
        KeyBarSymbol(text: "]", name: "Right square bracket"),
        KeyBarSymbol(text: "{", name: "Left brace"),
        KeyBarSymbol(text: "}", name: "Right brace"),
        KeyBarSymbol(text: "\\", name: "Backslash"),
    ]
}

/// The combinations in the menu of the ctrl key.
struct ControlShortcut: Identifiable {
    let letter: String
    let meaning: LocalizedStringKey
    var id: String { letter }

    static let all = [
        ControlShortcut(letter: "C", meaning: "Stop the program"),
        ControlShortcut(letter: "D", meaning: "End of input"),
        ControlShortcut(letter: "Z", meaning: "Pause the program"),
        ControlShortcut(letter: "R", meaning: "Search the history"),
        ControlShortcut(letter: "L", meaning: "Clear the screen"),
        ControlShortcut(letter: "A", meaning: "Start of the line"),
        ControlShortcut(letter: "E", meaning: "End of the line"),
    ]
}
