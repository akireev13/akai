//
//  Clipboard.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/02/2024.
//

import Foundation

#if os(macOS)
import AppKit
#else
import UIKit
#endif


final class Clipboard: Sendable {
    static let shared = Clipboard()
    
    func setString(_ message: String) {
#if os(iOS)
        UIPasteboard.general.string = message
#elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(message, forType: .string)
#endif
    }

    func setAnswer(_ markdown: String) {
#if os(macOS)
        guard MessageMarkdown.supports(markdown) else {
            setString(markdown)
            return
        }
        let text = NSMutableAttributedString(attributedString: MessageMarkdown.render(markdown, role: .assistant, scale: 1, dark: false).string)
        while let last = text.string.last, last.isWhitespace {
            let size = (String(last) as NSString).length
            text.deleteCharacters(in: NSRange(location: text.length - size, length: size))
        }
        let whole = NSRange(location: 0, length: text.length)
        text.removeAttribute(.foregroundColor, range: whole)
        text.removeAttribute(.backgroundColor, range: whole)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let rtf = text.rtf(from: whole, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
            pasteboard.setData(rtf, forType: .rtf)
        }
        pasteboard.setString(text.string, forType: .string)
#else
        setString(markdown)
#endif
    }
    
    func getImage() -> PlatformImage? {
        #if os(iOS)
        if let image = UIPasteboard.general.image {
            return image
        }
#elseif os(macOS)
        let pb = NSPasteboard.general
        let type = NSPasteboard.PasteboardType.tiff
        guard let imgData = pb.data(forType: type) else { return nil }
        return NSImage(data: imgData)
#endif
        return nil
    }
    
    func getText() -> String? {
#if os(iOS) || os(visionOS)
        return UIPasteboard.general.string
#elseif os(macOS)
        return NSPasteboard.general.string(forType: .string)
#endif
    }
}


