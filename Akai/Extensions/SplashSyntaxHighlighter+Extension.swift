//
//  SplashSyntaxHighlighter+Extension.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 12/03/2024.
//

import MarkdownUI
import SwiftUI
import Splash


struct SplashCodeSyntaxHighlighter: CodeSyntaxHighlighter {
  private let syntaxHighlighter: SyntaxHighlighter<TextOutputFormat>

  init(theme: Splash.Theme) {
    self.syntaxHighlighter = SyntaxHighlighter(format: TextOutputFormat(theme: theme))
  }

  func highlightCode(_ content: String, language: String?) -> Text {
      guard language != nil else {
      return Text(content)
    }

    return self.syntaxHighlighter.highlight(content)
  }
}

extension CodeSyntaxHighlighter where Self == SplashCodeSyntaxHighlighter {
  static func splash(theme: Splash.Theme) -> Self {
    SplashCodeSyntaxHighlighter(theme: theme)
  }
}

struct TextOutputFormat: OutputFormat {
    private let theme: Splash.Theme

    init(theme: Splash.Theme) {
    self.theme = theme
  }

  func makeBuilder() -> Builder {
    Builder(theme: self.theme)
  }
}

extension TextOutputFormat {
  struct Builder: OutputBuilder {
      private let theme: Splash.Theme
    private var accumulatedText: AttributedString

      fileprivate init(theme: Splash.Theme) {
      self.theme = theme
      self.accumulatedText = AttributedString()
    }

    mutating func addToken(_ token: String, ofType type: TokenType) {
      let color = self.theme.tokenColors[type] ?? self.theme.plainTextColor
      self.append(token, color: .init(color))
    }

    mutating func addPlainText(_ text: String) {
      self.append(text, color: .init(self.theme.plainTextColor))
    }

    mutating func addWhitespace(_ whitespace: String) {
      self.accumulatedText.append(AttributedString(whitespace))
    }

    func build() -> Text {
      Text(self.accumulatedText)
    }

    private mutating func append(_ text: String, color: SwiftUI.Color) {
      var piece = AttributedString(text)
      piece.swiftUI.foregroundColor = color
      self.accumulatedText.append(piece)
    }
  }
}
