import Foundation

enum APIError: LocalizedError {
    case http(Int, String)
    case other(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let msg): return "\(msg) (\(code))"
        case .other(let msg): return msg
        }
    }

    var isMissingRef: Bool {
        if case .http(let code, _) = self { return code == 404 || code == 409 }
        return false
    }
}

struct UploadItem: Sendable {
    let repoPath: String
    let fileURL: URL
}

func encodePath(_ p: String) -> String {
    p.split(separator: "/", omittingEmptySubsequences: true).map { seg -> String in
        let s = String(seg)
        return s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s
    }.joined(separator: "/")
}

struct GitHubAPI {
    let token: String

    // MARK: Core

    func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        accept: String = "application/vnd.github+json"
    ) async throws -> Data {
        guard var comps = URLComponents(string: "https://api.github.com" + path) else {
            throw APIError.other("Invalid URL")
        }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.other("Invalid URL") }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 120
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body = body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw APIError.other("No response") }
        guard (200..<300).contains(http.statusCode) else {
            var msg = "Request failed"
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let m = obj["message"] as? String {
                msg = m
            }
            throw APIError.http(http.statusCode, msg)
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(T.self, from: data)
    }

    private func contentsPath(_ repo: GHRepo, _ path: String) -> String {
        let base = "/repos/\(repo.fullName)/contents"
        let p = encodePath(path)
        return p.isEmpty ? base : base + "/" + p
    }

    // MARK: User & repos

    func currentUser() async throws -> GHUser {
        let d = try await send("GET", "/user")
        return try decode(GHUser.self, d)
    }

    func listRepos() async throws -> [GHRepo] {
        var all: [GHRepo] = []
        for page in 1...10 {
            let d = try await send("GET", "/user/repos", query: [
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "sort", value: "updated"),
                URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member")
            ])
            let r = try decode([GHRepo].self, d)
            all += r
            if r.count < 100 { break }
        }
        return all
    }

    func createRepo(name: String, description: String, isPrivate: Bool, readme: Bool) async throws {
        _ = try await send("POST", "/user/repos", body: [
            "name": name,
            "description": description,
            "private": isPrivate,
            "auto_init": readme
        ])
    }

    func deleteRepo(_ repo: GHRepo) async throws {
        _ = try await send("DELETE", "/repos/\(repo.fullName)")
    }

    // MARK: Branches

    func listBranches(_ repo: GHRepo) async throws -> [GHBranch] {
        let d = try await send("GET", "/repos/\(repo.fullName)/branches", query: [
            URLQueryItem(name: "per_page", value: "100")
        ])
        return try decode([GHBranch].self, d)
    }

    func refSha(repo: GHRepo, branch: String) async throws -> String {
        let d = try await send("GET", "/repos/\(repo.fullName)/git/ref/heads/\(encodePath(branch))")
        return try decode(GHRef.self, d).object.sha
    }

    func createBranch(repo: GHRepo, name: String, fromSha: String) async throws {
        _ = try await send("POST", "/repos/\(repo.fullName)/git/refs", body: [
            "ref": "refs/heads/\(name)",
            "sha": fromSha
        ])
    }

    func deleteBranch(repo: GHRepo, name: String) async throws {
        _ = try await send("DELETE", "/repos/\(repo.fullName)/git/refs/heads/\(encodePath(name))")
    }

    // MARK: Files

    func listContents(repo: GHRepo, path: String, ref: String) async throws -> [GHContent] {
        do {
            let d = try await send("GET", contentsPath(repo, path), query: [
                URLQueryItem(name: "ref", value: ref)
            ])
            let items = try decode([GHContent].self, d)
            return items.sorted { a, b in
                if a.isDir != b.isDir { return a.isDir }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        } catch let e as APIError {
            if case .http(let code, _) = e, code == 404 { return [] }
            throw e
        }
    }

    func rawFile(repo: GHRepo, path: String, ref: String) async throws -> Data {
        try await send(
            "GET", contentsPath(repo, path),
            query: [URLQueryItem(name: "ref", value: ref)],
            accept: "application/vnd.github.raw+json"
        )
    }

    @discardableResult
    func putFile(repo: GHRepo, path: String, message: String, content: Data, sha: String?, branch: String) async throws -> String? {
        var body: [String: Any] = [
            "message": message,
            "content": content.base64EncodedString(),
            "branch": branch
        ]
        if let sha = sha { body["sha"] = sha }
        let d = try await send("PUT", contentsPath(repo, path), body: body)
        return (try? decode(GHPutResult.self, d))?.content?.sha
    }

    func deleteFile(repo: GHRepo, path: String, sha: String, message: String, branch: String) async throws {
        _ = try await send("DELETE", contentsPath(repo, path), body: [
            "message": message,
            "sha": sha,
            "branch": branch
        ])
    }

    // MARK: Commits

    func listCommits(repo: GHRepo, branch: String, page: Int) async throws -> [GHCommit] {
        do {
            let d = try await send("GET", "/repos/\(repo.fullName)/commits", query: [
                URLQueryItem(name: "sha", value: branch),
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(page))
            ])
            return try decode([GHCommit].self, d)
        } catch let e as APIError {
            if case .http(let code, _) = e, code == 409 { return [] }
            throw e
        }
    }

    // MARK: Multi-file commit (Git Data API)

    func createBlob(repo: GHRepo, data: Data) async throws -> String {
        let d = try await send("POST", "/repos/\(repo.fullName)/git/blobs", body: [
            "content": data.base64EncodedString(),
            "encoding": "base64"
        ])
        return try decode(GHSha.self, d).sha
    }

    func pushFiles(
        repo: GHRepo,
        branch: String,
        message: String,
        items: [UploadItem],
        progress: @MainActor @escaping (Double) -> Void
    ) async throws {
        // Hapus duplikat path (yang terakhir menang)
        var seen = Set<String>()
        var pending: [UploadItem] = []
        for it in items.reversed() {
            if seen.insert(it.repoPath).inserted { pending.append(it) }
        }
        pending.reverse()
        guard !pending.isEmpty else { return }

        let base = "/repos/\(repo.fullName)"

        // Ambil HEAD branch. Kalau repo kosong, buat commit pertama lewat Contents API.
        var head: String? = nil
        do {
            head = try await refSha(repo: repo, branch: branch)
        } catch let e as APIError {
            if !e.isMissingRef { throw e }
        }
        if head == nil {
            let first = pending.removeFirst()
            let data = try Data(contentsOf: first.fileURL, options: .mappedIfSafe)
            try await putFile(repo: repo, path: first.repoPath, message: message, content: data, sha: nil, branch: branch)
            if pending.isEmpty {
                await progress(1)
                return
            }
            head = try await refSha(repo: repo, branch: branch)
        }
        guard let headSha = head else { throw APIError.other("Branch not found") }

        // Upload blob (3 paralel)
        var entries: [[String: Any]] = []
        var done = 0
        var i = 0
        let batchSize = 3
        while i < pending.count {
            let batch = Array(pending[i..<min(i + batchSize, pending.count)])
            let out: [(String, String)] = try await withThrowingTaskGroup(
                of: (String, String).self,
                returning: [(String, String)].self
            ) { group in
                for item in batch {
                    group.addTask {
                        let data = try Data(contentsOf: item.fileURL, options: .mappedIfSafe)
                        let sha = try await self.createBlob(repo: repo, data: data)
                        return (item.repoPath, sha)
                    }
                }
                var res: [(String, String)] = []
                for try await r in group { res.append(r) }
                return res
            }
            for (p, s) in out {
                entries.append(["path": p, "mode": "100644", "type": "blob", "sha": s])
            }
            done += batch.count
            await progress(Double(done) / Double(pending.count) * 0.9)
            i += batchSize
        }

        // Tree -> commit -> update ref
        let commitData = try await send("GET", "\(base)/git/commits/\(headSha)")
        let baseTree = try decode(GHGitCommit.self, commitData).tree.sha

        let treeData = try await send("POST", "\(base)/git/trees", body: [
            "base_tree": baseTree,
            "tree": entries
        ])
        let treeSha = try decode(GHSha.self, treeData).sha

        let newCommitData = try await send("POST", "\(base)/git/commits", body: [
            "message": message,
            "tree": treeSha,
            "parents": [headSha]
        ])
        let newSha = try decode(GHSha.self, newCommitData).sha

        _ = try await send("PATCH", "\(base)/git/refs/heads/\(encodePath(branch))", body: [
            "sha": newSha
        ])
        await progress(1)
    }
}
