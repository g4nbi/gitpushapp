import Foundation

struct GHUser: Codable {
    let login: String
    let name: String?
    let avatarUrl: String?
}

struct GHRepo: Codable, Identifiable, Hashable {
    struct Owner: Codable, Hashable { let login: String }

    let id: Int
    let name: String
    let fullName: String
    let isPrivate: Bool
    let description: String?
    let defaultBranch: String
    let owner: Owner

    enum CodingKeys: String, CodingKey {
        case id, name, fullName, isPrivate = "private", description, defaultBranch, owner
    }

    static func == (l: GHRepo, r: GHRepo) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct GHContent: Codable, Identifiable, Hashable {
    let name: String
    let path: String
    let sha: String
    let size: Int
    let type: String
    var id: String { path }
    var isDir: Bool { type == "dir" }
}

struct GHBranch: Codable, Identifiable {
    let name: String
    var id: String { name }
}

struct GHCommit: Codable, Identifiable {
    struct Person: Codable { let name: String; let date: String }
    struct Inner: Codable { let message: String; let author: Person }
    struct Account: Codable { let login: String }

    let sha: String
    let commit: Inner
    let author: Account?
    var id: String { sha }
}

struct GHSha: Codable { let sha: String }
struct GHRef: Codable {
    struct Obj: Codable { let sha: String }
    let object: Obj
}
struct GHGitCommit: Codable {
    let sha: String
    let tree: GHSha
}
struct GHPutResult: Decodable {
    struct C: Decodable { let sha: String }
    let content: C?
}
