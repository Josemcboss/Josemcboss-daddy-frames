import PhotosUI
import SwiftData
import SwiftUI

/// Librería propia: cada edición se guarda como parámetros sobre su original (o RAW) y se puede volver a editar.
struct LibraryView: View {
    var onOpen: (EditRecord) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \LibraryItem.created, order: .reverse) private var items: [LibraryItem]

    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var onlyFavorites = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var busy = false
    @State private var message: String?
    @State private var shareItem: ShareItem?
    @State private var confirmDelete = false

    private var shown: [LibraryItem] { onlyFavorites ? items.filter(\.favorite) : items }
    private var chosen: [LibraryItem] { items.filter { selected.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                grid
                if selecting { selectionBar }
            }
            .background(Theme.background)
            .navigationTitle(selecting ? String(format: L("library.selected"), selected.count) : L("library.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .overlay(alignment: .top) {
                if let message {
                    Text(message)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.black.opacity(0.85), in: Capsule())
                        .padding(.top, 8)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: message)
            .sheet(item: $shareItem) { item in ShareSheet(urls: item.urls) }
            .confirmationDialog(String(format: L("library.deleteConfirm"), selected.count),
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("library.delete"), role: .destructive) { deleteSelected() }
            }
            .onChange(of: picks) { _, new in importPicks(new) }
            .helpHost()
            .onAppear { TipCenter.shared.request("library") }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Cuadrícula

    private var grid: some View {
        ScrollView {
            if shown.isEmpty {
                Text(onlyFavorites ? L("library.noFavorites") : L("library.empty"))
                    .font(.system(size: 14)).foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center).padding(40)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(shown) { item in cell(item) }
            }
            .padding(4)
            .padding(.bottom, selecting ? 80 : 0)
        }
    }

    private func cell(_ item: LibraryItem) -> some View {
        let record = item.record
        let isSel = selected.contains(item.id)
        return Button {
            if selecting {
                if isSel { selected.remove(item.id) } else { selected.insert(item.id) }
            } else {
                dismiss()
                onOpen(record)
            }
        } label: {
            ZStack {
                Theme.panel
                if let t = EditStore.thumbnail(record) {
                    Image(uiImage: t).resizable().scaledToFill()
                }
            }
            .aspectRatio(0.8, contentMode: .fit)
            .clipped()
            .overlay(alignment: .topLeading) {
                if item.hasRaw { badge("RAW") }
            }
            .overlay(alignment: .bottomLeading) {
                if item.favorite {
                    Image(systemName: "heart.fill").font(.system(size: 12))
                        .foregroundStyle(Theme.amber).padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if selecting {
                    Image(systemName: isSel ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(isSel ? Theme.amber : Color.white)
                        .shadow(radius: 2).padding(6)
                }
            }
            .overlay { if isSel { Rectangle().stroke(Theme.amber, lineWidth: 3) } }
        }
        .contextMenu {
            Button { LibraryStore.setFavorite([item.id], !item.favorite) } label: {
                Label(item.favorite ? L("library.unfavorite") : L("library.favorite"),
                      systemImage: item.favorite ? "heart.slash" : "heart")
            }
            Button { selecting = true; selected = [item.id] } label: {
                Label(L("library.select"), systemImage: "checkmark.circle")
            }
            Button(role: .destructive) {
                selected = [item.id]; confirmDelete = true
            } label: { Label(L("library.delete"), systemImage: "trash") }
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 4).padding(.vertical, 2)
            .background(Theme.amber, in: RoundedRectangle(cornerRadius: 3))
            .padding(5)
    }

    // MARK: - Barras

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(L("library.close")) { dismiss() }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !selecting {
                Button { onlyFavorites.toggle() } label: {
                    Image(systemName: onlyFavorites ? "heart.fill" : "heart")
                }
                PhotosPicker(selection: $picks, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "photo.badge.plus")
                }
            }
            Button(selecting ? L("library.done") : L("library.select")) {
                selecting.toggle()
                if !selecting { selected = [] }
            }
            .disabled(items.isEmpty)
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 0) {
            action("square.and.arrow.up", L("library.share")) { share() }
            action("square.and.arrow.down", L("library.saveRoll")) { saveToRoll() }
            action("camera.filters", "Instagram") { instagram() }
            action("heart", L("library.favorite")) {
                let all = chosen.allSatisfy(\.favorite)
                LibraryStore.setFavorite(Array(selected), !all)
            }
            action("trash", L("library.delete")) { confirmDelete = true }
        }
        .padding(.vertical, 8)
        .background(Theme.panel)
        .disabled(selected.isEmpty || busy)
        .opacity(selected.isEmpty ? 0.5 : 1)
        .overlay { if busy { ProgressView().tint(.white) } }
    }

    private func action(_ icon: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 18))
                Text(title).font(.system(size: 9, weight: .medium, design: .monospaced))
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    // MARK: - Acciones

    private func flash(_ text: String) {
        message = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if message == text { message = nil }
        }
    }

    private func share() {
        let records = chosen.map(\.record)
        busy = true
        Task.detached {
            let urls = records.compactMap { LibraryExporter.tempFile($0) }
            await MainActor.run {
                busy = false
                if urls.isEmpty { flash(L("library.exportFail")) } else { shareItem = ShareItem(urls: urls) }
            }
        }
    }

    private func saveToRoll() {
        let records = chosen.map(\.record)
        busy = true
        Task.detached {
            var saved = 0
            var failure: String?
            for r in records {
                guard let data = LibraryExporter.render(r) else { continue }
                do {
                    try await PhotoSaver.save(processed: data, raw: nil)
                    saved += 1
                } catch {
                    failure = error.localizedDescription
                    break
                }
            }
            await MainActor.run {
                busy = false
                if let failure { flash(failure) }
                else { flash(String(format: L("library.saved"), saved)) }
            }
        }
    }

    private func instagram() {
        guard chosen.count == 1, let record = chosen.first?.record else {
            flash(L("library.instagramOne")); return
        }
        busy = true
        Task.detached {
            let data = LibraryExporter.render(record)
            let url = LibraryExporter.tempFile(record)
            await MainActor.run {
                busy = false
                if let data, LibraryExporter.openInstagramStories(data) { return }
                if let url { shareItem = ShareItem(url: url) } else { flash(L("library.exportFail")) }
            }
        }
    }

    private func deleteSelected() {
        for item in chosen { EditStore.delete(item.record) }
        selected = []
        selecting = false
    }

    private func importPicks(_ new: [PhotosPickerItem]) {
        guard !new.isEmpty else { return }
        busy = true
        Task {
            var count = 0
            for pick in new {
                if let data = try? await pick.loadTransferable(type: Data.self),
                   EditStore.create(original: data, raw: nil, source: "photos") != nil {
                    count += 1
                }
            }
            picks = []
            busy = false
            flash(count > 0 ? String(format: L("library.imported"), count) : L("toast.importFail"))
        }
    }
}
