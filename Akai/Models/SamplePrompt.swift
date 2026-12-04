//
//  SamplePrompt.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation

struct SamplePrompts: Identifiable, Hashable {
    enum SamplePromptType {
        case question
        case action
        
        var icon: String {
            switch self {
            case .question:
                return "questionmark.circle"
            case .action:
                return "lightbulb.circle"
            }
        }
    }
    
    var prompt: String
    var type: SamplePromptType
    
    var id: String {
        prompt
    }
}

// MARK: - Sample Data
extension SamplePrompts {
    static let samples: [SamplePrompts] = [
        .init(prompt: String(localized: "Summarise this document in five bullet points"), type: .action),
        .init(prompt: String(localized: "Help me write a polite reply to a difficult email"), type: .action),
        .init(prompt: String(localized: "Plan a three-day trip to Lisbon"), type: .action),
        .init(prompt: String(localized: "Explain how a mortgage works, simply"), type: .question),
        .init(prompt: String(localized: "What should I cook tonight with what is in my fridge?"), type: .question),
        .init(prompt: String(localized: "Give me ten gift ideas for a friend who loves books"), type: .action),
        .init(prompt: String(localized: "Translate my message into natural English"), type: .action),
        .init(prompt: String(localized: "Make a weekly workout plan for a beginner"), type: .action),
        .init(prompt: String(localized: "Why is the sky blue? Explain like I am five"), type: .question),
        .init(prompt: String(localized: "Check my text for mistakes and make it clearer"), type: .action),
    ]
    
    static var shuffled: [SamplePrompts] {
        return samples.shuffled()
    }
}
