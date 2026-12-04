import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var viewModel: PlayerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [LRCLibTrack] = []
    @State private var isSearching = false
    @State private var hasSearched = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()

                VStack(spacing: 14) {
                    searchBar
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    if isSearching {
                        Spacer()
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.2)
                        Text("Searching synced lyrics…")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.top, 8)
                        Spacer()
                    } else if results.isEmpty {
                        Spacer()
                        VStack(spacing: 10) {
                            Image(systemName: hasSearched ? "music.note.list" : "magnifyingglass")
                                .font(.system(size: 36, weight: .light))
                                .foregroundStyle(.white.opacity(0.6))
                            Text(hasSearched ? "No matching songs found" : "Search any song or artist")
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("Powered by LRCLIB synced lyrics")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(results) { item in
                                    Button {
                                        viewModel.loadSearchedSong(item)
                                        dismiss()
                                    } label: {
                                        searchResultRow(item)
                                    }
                                    .buttonStyle(GlassPressStyle())
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 24)
                        }
                    }
                }
            }
            .navigationTitle("Search Lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.65))

            TextField("Song title or artist…", text: $query)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .submitLabel(.search)
                .onSubmit {
                    performSearch()
                }

            if !query.isEmpty {
                Button {
                    query = ""
                    results = []
                    hasSearched = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlass(cornerRadius: 18, tintOpacity: 0.1)
    }

    private func searchResultRow(_ item: LRCLibTrack) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.trackName)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text([item.artistName, item.albumName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • "))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                if item.syncedLyrics != nil {
                    Text("SYNCED")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.green.opacity(0.35)))
                        .overlay(Capsule().strokeBorder(Color.green.opacity(0.7), lineWidth: 0.7))
                } else {
                    Text("PLAIN")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }

                if let duration = item.duration {
                    Text(formatDuration(duration))
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlass(cornerRadius: 18, tintOpacity: 0.06)
    }

    private func performSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        hasSearched = true

        Task {
            let found = await viewModel.searchSongs(query: trimmed)
            results = found
            isSearching = false
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
