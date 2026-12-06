import SwiftUI

struct ParamSlider: View {
    let title: String
    var help: String? = nil
    @Binding var value: Double
    var range: ClosedRange<Double> = -1...1
    var step: Double? = nil
    var format: String = "%+.2f"

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.dim)
                .frame(width: 84, alignment: .leading)
                .onTapGesture(count: 2) { value = 0 }
                .modifier(OptionalHelp(topic: help))
            slider
            Text(String(format: format, value))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 46, alignment: .trailing)
                .onTapGesture(count: 2) { value = 0 }
        }
        .frame(height: 30)
    }

    @ViewBuilder private var slider: some View {
        if let step {
            Slider(value: $value, in: range, step: step).tint(Theme.amber)
        } else {
            Slider(value: $value, in: range).tint(Theme.amber)
        }
    }
}

struct OptionalHelp: ViewModifier {
    let topic: String?
    func body(content: Content) -> some View {
        if let topic { content.helpBadge(topic) } else { content }
    }
}
