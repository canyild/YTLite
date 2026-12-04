import SwiftUI

/// The A–Z rail. Drag a finger up and down it to move through the whole list;
/// letters near the finger swell and bow outwards like a wave.
struct WaveScroller: View {
    let letters: [String]
    var onSelect: (String) -> Void

    @State private var activeIndex: Int?
    @State private var touchY: CGFloat = 0

    private let itemHeight: CGFloat = 19
    private let reach: CGFloat = 44      // how far the wave spreads, in points
    private let amplitude: CGFloat = 38  // how far letters bow out

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                let pull = influence(at: index)
                Text(letter)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(index == activeIndex ? .primary : .secondary)
                    .frame(width: 30, height: itemHeight)
                    .scaleEffect(1 + 0.7 * pull)
                    .offset(x: -amplitude * pull)
            }
        }
        .padding(.leading, 14)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    touchY = value.location.y
                    let index = min(max(Int(value.location.y / itemHeight), 0), letters.count - 1)
                    if index != activeIndex {
                        activeIndex = index
                        onSelect(letters[index])
                    }
                }
                .onEnded { _ in activeIndex = nil }
        )
        .overlay(alignment: .topTrailing) {
            if let activeIndex, letters.indices.contains(activeIndex) {
                Text(letters[activeIndex])
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .frame(width: 64, height: 64)
                    .glassEffect(.regular, in: .circle)
                    .offset(x: -96, y: touchY - 32)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(duration: 0.28), value: activeIndex == nil)
        .sensoryFeedback(.selection, trigger: activeIndex)
        .accessibilityElement()
        .accessibilityLabel("Alphabet index")
    }

    /// 0…1: how strongly the letter at `index` is pulled towards the finger.
    private func influence(at index: Int) -> CGFloat {
        guard activeIndex != nil else { return 0 }
        let distance = (CGFloat(index) + 0.5) * itemHeight - touchY
        return exp(-(distance * distance) / (2 * reach * reach))
    }
}
