//
//  ContentModerationService.swift
//  Beans&Bites
//
//  Filters profanity, slurs, and bullying/harassment phrases across
//  Community posts, custom channels, and live channel messages.
//

import Foundation

struct ModerationResult {
    let isAllowed: Bool
    let warningMessage: String?

    static let allowed = ModerationResult(isAllowed: true, warningMessage: nil)
}

enum ContentModerationService {
    private static let blockedExactWords: Set<String> = [
        // Severe English profanity & slurs (+ censored variants)
        "fuck", "fucker", "fucking", "fucked", "motherfucker", "mf", "fck", "fcuk", "fuk",
        "shit", "shitty", "bullshit", "sht", "shyt",
        "bitch", "bitches", "bitchy", "btch",
        "ass", "asshole", "bastard", "dick", "dickhead", "dck", "cock", "pussy",
        "cunt", "cnt", "whore", "slut", "crap", "piss", "twat", "wanker",
        // Bullying / harassment insults
        "idiot", "idiots", "moron", "dumbass", "stupid", "loser", "losers",
        "pathetic", "worthless", "ugly", "trash", "garbage", "freak", "weirdo",
        "retard", "retarded", "scum", "clown",
        // Hindi / Punjabi transliterated cuss & bullying terms
        "bc", "mc", "bhenchod", "behenchod", "madarchod", "chutiya", "chutiye",
        "harami", "kamina", "kamine", "kutta", "kutti", "gadha", "gandu",
        "bhosdike", "bhosdi", "lodu", "lauda", "randi", "saala", "saale",
        "bakwas", "ullu"
    ]

    private static let blockedPhrases: [String] = [
        "kill yourself",
        "kys",
        "go die",
        "nobody likes you",
        "hate you",
        "you suck",
        "shut up",
        "get lost",
        "you are dumb",
        "you are stupid",
        "you're stupid",
        "you are an idiot",
        "you're an idiot",
        "piece of shit",
        "son of a bitch"
    ]

    static func validate(_ fields: String?...) -> ModerationResult {
        let combined = fields
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !combined.isEmpty else { return .allowed }

        let lowered = combined.lowercased()

        // 1. Check multi-word harassment phrases
        for phrase in blockedPhrases {
            if lowered.contains(phrase) {
                return ModerationResult(
                    isAllowed: false,
                    warningMessage: "Keep Beans & Bites kind — bullying, harassment, and profanity aren’t allowed."
                )
            }
        }

        // 2. Check normalized tokens (handles leetspeak & censored punctuation like f*ck, b1tch)
        let rawTokens = lowered.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        for token in rawTokens {
            let deobfuscated = normalizeObfuscation(token)
            let subwords = deobfuscated
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }

            for word in subwords {
                if blockedExactWords.contains(word) {
                    return ModerationResult(
                        isAllowed: false,
                        warningMessage: "Keep Beans & Bites respectful — profanity and bullying words aren’t allowed."
                    )
                }
            }
        }

        return .allowed
    }

    private static func normalizeObfuscation(_ token: String) -> String {
        var result = ""
        for scalar in token.unicodeScalars {
            switch scalar {
            case "@": result.append("a")
            case "$": result.append("s")
            case "1", "!": result.append("i")
            case "3": result.append("e")
            case "0": result.append("o")
            case "5": result.append("s")
            case "7": result.append("t")
            case "*", "_", "-":
                // Collapse inline obfuscation like f*ck -> fck or sh*t -> sht, wait: keep standard check clean
                continue
            default:
                result.append(Character(scalar))
            }
        }
        return result
    }
}
