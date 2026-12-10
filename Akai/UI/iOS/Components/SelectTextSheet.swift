//
//  SelectTextSheet.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 01/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(iOS) || os(visionOS)
import SwiftUI
import UIKit

struct SelectTextSheet: View {
    @Environment(\.presentationMode) var presentationMode
    @FocusState private var isTextEditorFocused: Bool
    
    var text: String
    var body: some View {
        VStack {
            ZStack {
                Text("Select Text")
                    .appFont(size: 16)
                    .fontWeight(.bold)
                
                HStack {
                    Spacer()
                    Button(action: {presentationMode.wrappedValue.dismiss()}) {
                        Image(systemName: "x.circle.fill")
                            .padding(7)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                }
                .padding()
            }
            
            TextEditor(text: .constant(text))
                .focusable()
                .focused($isTextEditorFocused)
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { obj in
                    if let textField = obj.object as? UITextView {
                        textField.selectedTextRange = textField.textRange(from: textField.beginningOfDocument, to: textField.endOfDocument)
                    }
                }
            #if os(visionOS)
                .frame(width: 600, height: 600)
            #endif
            
        }
        .textSelection(.enabled)
        .groupedSheet()
        .onAppear {
            isTextEditorFocused = true
        }
        
    }
}


#endif
