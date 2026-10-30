import SwiftUI

struct CommitsView: View {
    let repo: GHRepo
    let branch: String

    @EnvironmentObject private var auth: AuthStore
    @State private var commits: [GHCommit] = []
    @State private var page = 1
    @State private var canMore = false
    @State private var loaded = false
    @State private var errorText: String?

    private static let isoFormatter = ISO8601DateFormatter()
    private static let relFormatter = RelativeDateTimeFormatter()

    var body: some View {
        List {
            ForEach(commits) { c in
                VStack(alignment: .leading, spacing: 4) {
                    Text(firstLine(c.commit.message)).lineLimit(2)
                    HStack {
                        Text("\(c.author?.login ?? c.commit.author.name) · \(relative(c.commit.author.date))")
                        Spacer()
                        Text(String(c.sha.prefix(7))).font(.system(.caption, design: .monospaced))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
            if canMore {
                Button("Load more") {
                    Task { @MainActor in await load(reset: false) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if !loaded {
                ProgressView()
            } else if commits.isEmpty {
                Text("No commits").foregroundStyle(.secondary)
            }
        }
        .refreshable { await load(reset: true) }
        .task(id: branch) { await load(reset: true) }
        .errorAlert($errorText)
    }

    private func firstLine(_ s: String) -> String {
        s.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? s
    }

    private func relative(_ iso: String) -> String {
        guard let d = Self.isoFormatter.date(from: iso) else { return iso }
        return Self.relFormatter.localizedString(for: d, relativeTo: Date())
    }

    @MainActor
    private func load(reset: Bool) async {
        guard let api = auth.api else { return }
        let p = reset ? 1 : page + 1
        do {
            let r = try await api.listCommits(repo: repo, branch: branch, page: p)
            commits = reset ? r : commits + r
            page = p
            canMore = r.count == 30
        } catch {
            if !isCancellation(error) { errorText = error.localizedDescription }
        }
        loaded = true
    }
}
