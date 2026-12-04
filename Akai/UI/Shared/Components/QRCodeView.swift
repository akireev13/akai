import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

struct QRCodeView: View {
    let text: String

    private static let context = CIContext()

    var body: some View {
        Group {
            if let image = Self.makeImage(from: text) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "qrcode")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color(.systemGray))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(20)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("QR code"))
    }

    private static func makeImage(from text: String) -> CGImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent)
    }
}

#Preview {
    QRCodeView(text: "https://claude.ai")
        .frame(width: 240, height: 240)
        .padding()
}
