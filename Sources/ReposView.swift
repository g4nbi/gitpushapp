import SwiftUI

struct ReposView: View {
    @EnvironmentObject private var auth: AuthStore
    @State private var repos: [GHRepo] = []
    @State private var loaded = false
    @State private var search = ""
    @State private var showCreate = false
    @State private var errorText: String?

    private var filtered: [GHRepo] {
        let q = search.trimmed
        if q.isEmpty { return repos }
        return repos.filter { $0.fullName.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { repo in
                NavigationLink(value: repo) {
                    RepoRow(repo: repo, me: auth.user?.login)
                }
            }
            .listStyle(.plain)
            .overlay {
                if !loaded {
                    ProgressView()
                } else if repos.isEmpty {
                    Text("No repositories").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Repositories")
            .navigationDestination(for: GHRepo.self) { repo in
                RepoView(repo: repo) { deleted in
                    repos.removeAll { $0.id == deleted.id }
                }
            }
            .searchable(text: $search)
            .refreshable { await load() }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        if let u = auth.user { Text(u.login) }
                        Button(role: .destructive) {
                            auth.signOut()
                        } label: {
                            Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showCreate = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateRepoView { await load() }
            }
            .task { await load() }
            .errorAlert($errorText)
        }
    }

    @MainActor
    private func load() async {
        guard let api = auth.api else { return }
        do {
            repos = try await api.listRepos()
        } catch {
            if !isCancellation(error) { errorText = error.localizedDescription }
        }
        loaded = true
    }
}

struct RepoRow: View {
    let repo: GHRepo
    let me: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(repo.name).font(.headline)
                if repo.isPrivate {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let me = me, repo.owner.login != me {
                Text(repo.owner.login).font(.caption).foregroundStyle(.secondary)
            }
            if let d = repo.description, !d.isEmpty {
                Text(d).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

struct CreateRepoView: View {
    let onCreated: () async -> Void
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var desc = ""
    @State private var isPrivate = true
    @State private var readme = true
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Description (optional)", text: $desc)
                }
                Section {
                    Toggle("Private", isOn: $isPrivate)
                    Toggle("Add README", isOn: $readme)
                }
            }
            .navigationTitle("New Repository")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Create") { create() }
                        .disabled(name.trimmed.isEmpty || busy)
                }
            }
            .errorAlert($errorText)
        }
    }

    private func create() {
        guard let api = auth.api else { return }
        busy = true
        Task { @MainActor in
            do {
                try await api.createRepo(name: name.trimmed, description: desc.trimmed, isPrivate: isPrivate, readme: readme)
                await onCreated()
                dismiss()
            } catch {
                errorText = error.localizedDescription
                busy = false
            }
        }
    }
}
