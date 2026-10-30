import SwiftUI

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

func isCancellation(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let u = error as? URLError, u.code == .cancelled { return true }
    return false
}

func joinPath(_ parts: [String]) -> String {
    parts
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }
        .filter { !$0.isEmpty }
        .joined(separator: "/")
}

struct AlertInfo: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var closesSheet = false
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Error",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
