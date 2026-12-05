//
//  AVSpeechSynthesisVoice+Extension.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 27/05/2024.
//

import Foundation
import AVFoundation

extension AVSpeechSynthesisVoice {
    var prettyName: String {
        let name = self.name
        if name.lowercased().contains("default") || name.lowercased().contains("premium") || name.lowercased().contains("enhanced") {
            return name
        }
        
        let qualityString = {
            switch self.quality.rawValue {
            case 1: return String(localized: "Default")
            case 2: return String(localized: "Enhanced")
            case 3: return String(localized: "Premium")
            default: return String(localized: "Unknown")
            }
        }()
        
        return "\(name) (\(qualityString))"
    }
}
