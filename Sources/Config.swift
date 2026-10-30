import Foundation

enum Config {
    /// Client ID dari GitHub OAuth App (Enable Device Flow harus aktif).
    /// Bisa dikosongkan, nanti diisi lewat layar login.
    static let defaultClientID = ""
    static let scopes = "repo delete_repo workflow"
}
