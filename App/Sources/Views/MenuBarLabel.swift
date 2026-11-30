import SwiftUI

/// The menu bar item: a template glyph and, when it is not zero, the counter.
///
/// The SF Symbol is a placeholder; the owner approves the final glyph in milestone M3.
struct MenuBarLabel: View {
    let counter: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "shippingbox")
            if counter > 0 {
                Text(verbatim: "\(counter)")
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(counter > 0 ? "Maintenance Watcher, \(counter) to review" : "Maintenance Watcher")
    }
}

#Preview("With counter") {
    MenuBarLabel(counter: 7).padding()
}

#Preview("Zero") {
    MenuBarLabel(counter: 0).padding()
}
