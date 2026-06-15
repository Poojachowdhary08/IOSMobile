import SwiftUI
import WebKit
import Combine

// MARK: - Models

struct ApiFile: Codable, Hashable {
    let file_id: String
    let task_id: Int?
    let file_url: String
    let file_name: String
    let file_size: Int?
    let file_type: String
    let update_id: Int?
    let schedule_id: Int?
    let uploaded_at: String?
}

struct ApiResponse: Codable {
    let files: [PropertyFilesGroup]

    struct PropertyFilesGroup: Codable {
        let propertyid: String
        let files: [ApiFile]
    }
}

struct DocumentItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let subtitle: String
    let imageUrl: String
    let fileType: String
    let fileUrl: String
    let uploadedAt: String?
    let uploadedAtTs: TimeInterval
}

enum FolderKey: String, CaseIterable, Hashable, Codable {
    case pdf
    case images
    case others
}

// Local folder section container to fix missing type error
struct FolderSection: Hashable {
    let title: String
    let items: [DocumentItem]
}

enum ViewMode: String, CaseIterable, Codable {
    case grid
    case list
}

enum SortKey: String, CaseIterable, Codable {
    case name
    case date
}

enum SortOrder: String, CaseIterable, Codable {
    case asc
    case desc
}

// MARK: - ViewModel

@MainActor
final class PropertyHistoryViewModel: ObservableObject {
    @Published var documents: [DocumentItem] = []
    @Published var loading = false
    @Published var errorMessage: String? = nil
    @Published var activeFolder: FolderKey? = nil

    let propertyId: String

    static let defaultIconURL =
        "https://cdn.usegalileo.ai/sdxl10/b3dc7877-4a8a-48df-972d-014d03411c70.png"

    init(propertyId: String) {
        self.propertyId = propertyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? "LAK_RES_001_LuxuryVilla"
        : propertyId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fetchFiles() async {
        guard !propertyId.isEmpty else { return }

        loading = true
        errorMessage = nil
        defer { loading = false }

        do {
            guard let url = URL(string: "https://test.datso.io/file/property/\(propertyId)") else {
                throw URLError(.badURL)
            }

            let (data, response) = try await URLSession.shared.data(from: url)

            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(ApiResponse.self, from: data)
            let fileList = decoded.files.first?.files ?? []

            let mapped: [DocumentItem] = fileList.enumerated().map { index, file in
                let ext: String = {
                    if let dot = file.file_name.split(separator: ".").last, file.file_name.contains(".") {
                        return dot.uppercased()
                    }
                    return "FILE"
                }()

                let isImage = file.file_type.lowercased().hasPrefix("image/")
                let uploadedAt = file.uploaded_at
                let ts = Self.parseDate(uploadedAt)?.timeIntervalSince1970 ?? 0

                return DocumentItem(
                    id: index + 1,
                    title: file.file_name,
                    subtitle: ext,
                    imageUrl: isImage ? file.file_url : Self.defaultIconURL,
                    fileType: file.file_type,
                    fileUrl: file.file_url,
                    uploadedAt: uploadedAt,
                    uploadedAtTs: ts
                )
            }

            self.documents = mapped
            ensureActiveFolder()
        } catch {
            self.documents = []
            self.errorMessage = "Failed to load files"
        }
    }

    var folders: [FolderKey: FolderSection] {
        var pdfs: [DocumentItem] = []
        var images: [DocumentItem] = []
        var others: [DocumentItem] = []

        for item in documents {
            if item.fileType == "application/pdf" {
                pdfs.append(item)
            } else if item.fileType.lowercased().hasPrefix("image/") {
                images.append(item)
            } else {
                others.append(item)
            }
        }

        return [
            .pdf: FolderSection(title: "Plans", items: pdfs),
            .images: FolderSection(title: "Images", items: images),
            .others: FolderSection(title: "Other Files", items: others),
        ]
    }

    var availableTabs: [(key: FolderKey, title: String, count: Int, emoji: String)] {
        let order: [FolderKey] = [.pdf, .images, .others]
        let emojiMap: [FolderKey: String] = [
            .pdf: "📄",
            .images: "🖼️",
            .others: "📎"
        ]

        return order.compactMap { key in
            guard let folder = folders[key], !folder.items.isEmpty else { return nil }
            return (key, folder.title, folder.items.count, emojiMap[key] ?? "📁")
        }
    }

    func ensureActiveFolder() {
        if let activeFolder, let folder = folders[activeFolder], !folder.items.isEmpty {
            return
        }

        let order: [FolderKey] = [.pdf, .images, .others]
        activeFolder = order.first(where: { !(folders[$0]?.items.isEmpty ?? true) })
    }

    func activeItems(sortKey: SortKey, sortOrder: SortOrder) -> [DocumentItem] {
        guard let activeFolder, let items = folders[activeFolder]?.items else { return [] }
        return sortItems(items, sortKey: sortKey, sortOrder: sortOrder)
    }

    func sortItems(_ items: [DocumentItem], sortKey: SortKey, sortOrder: SortOrder) -> [DocumentItem] {
        items.sorted { a, b in
            switch sortKey {
            case .name:
                let cmp = a.title.localizedCaseInsensitiveCompare(b.title)
                if sortOrder == .asc {
                    return cmp == .orderedAscending
                } else {
                    return cmp == .orderedDescending
                }
            case .date:
                if sortOrder == .asc {
                    return a.uploadedAtTs < b.uploadedAtTs
                } else {
                    return a.uploadedAtTs > b.uploadedAtTs
                }
            }
        }
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: raw) { return d }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd"
        ]

        for f in formats {
            formatter.dateFormat = f
            if let d = formatter.date(from: raw) {
                return d
            }
        }

        return nil
    }
}

// MARK: - Main View

struct PropertyHistoryView: View {
    let propertyId: String
    let projectId: String?
    let userDetails: Any?

    @StateObject private var vm: PropertyHistoryViewModel
    @Environment(\.openURL) private var openURL

    private let pageSize = 21

    @State private var previewVisible = false
    @State private var previewImageUrl: String? = nil

    @State private var pdfPreviewVisible = false
    @State private var previewPdfUrl: String? = nil

    @State private var visibleCount = 21
    @State private var viewMode: ViewMode = .grid
    @State private var sortKey: SortKey = .name
    @State private var sortOrder: SortOrder = .asc

    init(propertyId: String, projectId: String? = nil, userDetails: Any? = nil) {
        self.propertyId = propertyId
        self.projectId = projectId
        self.userDetails = userDetails
        _vm = StateObject(wrappedValue: PropertyHistoryViewModel(propertyId: propertyId))
    }

    var body: some View {
        SafeAreaViewContainer {
            Group {
                if vm.loading {
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Loading files...")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = vm.errorMessage {
                    VStack(spacing: 12) {
                        Text(error)
                            .foregroundColor(.red)
                        Button("Retry") {
                            Task { await vm.fetchFiles() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if !vm.availableTabs.isEmpty {
                                tabsView
                            }

                            if vm.activeFolder != nil {
                                controlsRow
                            }

                            contentView
                        }
                        .padding(16)
                    }
                }
            }
        }
        .background(Color.white)
        .task {
            await vm.fetchFiles()
            loadPrefsForActiveFolder()
        }
        .onChange(of: vm.activeFolder) { _, _ in
            visibleCount = pageSize
            loadPrefsForActiveFolder()
        }
        .onChange(of: sortKey) { _, _ in savePrefsForActiveFolder() }
        .onChange(of: sortOrder) { _, _ in savePrefsForActiveFolder() }
        .onChange(of: viewMode) { _, _ in savePrefsForActiveFolder() }

        .sheet(isPresented: $previewVisible) {
            if let imageUrl = previewImageUrl {
                ImagePreviewScreen(imageUrl: imageUrl)
            }
        }

        .sheet(isPresented: $pdfPreviewVisible) {
            if let pdfUrl = previewPdfUrl {
                PDFPreviewScreen(pdfUrl: pdfUrl)
            }
        }
    }

    // MARK: - Views

    private var tabsView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(vm.availableTabs, id: \.key) { tab in
                    let isActive = tab.key == vm.activeFolder

                    Button {
                        vm.activeFolder = tab.key
                        visibleCount = pageSize
                    } label: {
                        Text("\(tab.emoji) \(tab.title)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(isActive ? .white : Color.ph_hex("#111827"))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(isActive ? Color.ph_hex("#007AFF") : Color.ph_hex("#F2F5FF"))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(isActive ? Color.ph_hex("#007AFF") : Color.ph_hex("#D4DBF3"), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }

    private var controlsRow: some View {
        HStack(alignment: .center) {
            HStack(spacing: 6) {
                Text("Sort:")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)

                SmallPillButton(
                    title: "Name",
                    isActive: sortKey == .name,
                    activeColor: Color.ph_hex("#007AFF")
                ) {
                    sortKey = .name
                }

                SmallPillButton(
                    title: "Date",
                    isActive: sortKey == .date,
                    activeColor: Color.ph_hex("#007AFF")
                ) {
                    sortKey = .date
                }

                Button {
                    sortOrder = (sortOrder == .asc) ? .desc : .asc
                } label: {
                    Image(systemName: sortOrder == .asc ? "arrow.up.circle" : "arrow.down.circle")
                        .foregroundColor(Color.ph_hex("#007AFF"))
                        .font(.system(size: 18))
                }
            }

            Spacer()

            HStack(spacing: 6) {
                SmallPillButton(
                    title: "List",
                    isActive: viewMode == .list,
                    activeColor: Color.ph_hex("#007AFF")
                ) {
                    viewMode = .list
                }

                SmallPillButton(
                    title: "Grid",
                    isActive: viewMode == .grid,
                    activeColor: Color.ph_hex("#007AFF")
                ) {
                    viewMode = .grid
                }
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        let items = vm.activeItems(sortKey: sortKey, sortOrder: sortOrder)
        let visibleItems = Array(items.prefix(visibleCount))

        if vm.activeFolder == nil {
            Text("No files found.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 30)
        } else if items.isEmpty {
            Text("No files found.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 30)
        } else {
            VStack(spacing: 10) {
                if viewMode == .grid {
                    gridView(items: visibleItems)
                } else {
                    listView(items: visibleItems)
                }

                if items.count > visibleItems.count {
                    Button {
                        visibleCount = min(visibleCount + pageSize, items.count)
                    } label: {
                        Text("Load more (\(items.count - visibleItems.count) remaining)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.ph_hex("#007AFF"))
                            .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private func gridView(items: [DocumentItem]) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]

        return LazyVGrid(columns: columns, spacing: 14) {
            ForEach(items) { item in
                Button {
                    handleOpenItem(item)
                } label: {
                    VStack(spacing: 6) {
                        AsyncImage(url: URL(string: item.imageUrl)) { phase in
                            switch phase {
                            case .empty:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.gray.opacity(0.15))
                                    .overlay(ProgressView())
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            case .failure:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.gray.opacity(0.15))
                                    .overlay(
                                        Image(systemName: "doc")
                                            .foregroundStyle(.secondary)
                                    )
                            @unknown default:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.gray.opacity(0.15))
                            }
                        }
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                        Text(item.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.ph_hex("#111827"))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)

                        Text(item.subtitle + dateSuffix(item.uploadedAt))
                            .font(.system(size: 10))
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.ph_hex("#B7B7B7"), lineWidth: 1.5)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func listView(items: [DocumentItem]) -> some View {
        VStack(spacing: 10) {
            ForEach(items) { item in
                Button {
                    handleOpenItem(item)
                } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: URL(string: item.imageUrl)) { phase in
                            switch phase {
                            case .empty:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.gray.opacity(0.15))
                                    .overlay(ProgressView())
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            case .failure:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.gray.opacity(0.15))
                                    .overlay(
                                        Image(systemName: "doc")
                                            .foregroundStyle(.secondary)
                                    )
                            @unknown default:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.gray.opacity(0.15))
                            }
                        }
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color.ph_hex("#111827"))
                                .lineLimit(1)

                            Text(item.subtitle + dateSuffix(item.uploadedAt))
                                .font(.system(size: 11))
                                .foregroundColor(Color.ph_hex("#111827"))
                                .lineLimit(1)
                        }

                        Spacer()
                    }
                    .padding(12)
                    .background(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.ph_hex("#C8C8C8"), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Actions

    private func handleOpenItem(_ item: DocumentItem) {
        if item.fileType.lowercased().hasPrefix("image/") {
            previewImageUrl = item.fileUrl
            previewVisible = true
            return
        }

        if item.fileType == "application/pdf" {
            previewPdfUrl = item.fileUrl
            pdfPreviewVisible = true
            return
        }

        openExternal(item.fileUrl)
    }

    private func openExternal(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        openURL(url)
    }

    private func dateSuffix(_ uploadedAt: String?) -> String {
        guard let uploadedAt, uploadedAt.count >= 10 else { return "" }
        let datePart = String(uploadedAt.prefix(10))
        return " • \(datePart)"
    }

    // MARK: - Prefs

    private func prefsKey(folder: FolderKey) -> String {
        "propertyHistoryPrefs:\(vm.propertyId):\(folder.rawValue)"
    }

    private func loadPrefsForActiveFolder() {
        guard let folder = vm.activeFolder else { return }

        if let raw = UserDefaults.standard.string(forKey: prefsKey(folder: folder)),
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(FolderPrefs.self, from: data) {
            sortKey = decoded.sortKey
            sortOrder = decoded.sortOrder
            viewMode = decoded.viewMode
            visibleCount = pageSize
            return
        }

        if folder == .images {
            sortKey = .date
            sortOrder = .desc
        } else {
            sortKey = .name
            sortOrder = .asc
        }
        viewMode = .grid
        visibleCount = pageSize
    }

    private func savePrefsForActiveFolder() {
        guard let folder = vm.activeFolder else { return }

        let prefs = FolderPrefs(sortKey: sortKey, sortOrder: sortOrder, viewMode: viewMode)
        if let data = try? JSONEncoder().encode(prefs),
           let str = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(str, forKey: prefsKey(folder: folder))
        }
    }
}

// MARK: - Folder Prefs

struct FolderPrefs: Codable {
    let sortKey: SortKey
    let sortOrder: SortOrder
    let viewMode: ViewMode
}

// MARK: - PDF Preview

struct PDFPreviewScreen: View {
    let pdfUrl: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var viewerURL: String {
        let encoded = pdfUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? pdfUrl
        return "https://drive.google.com/viewerng/viewer?embedded=true&url=\(encoded)"
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.95)
                .ignoresSafeArea()

            PDFWebView(urlString: viewerURL)
                .padding(.top, 70)

            HStack {
                Button {
                    if let url = URL(string: pdfUrl) {
                        openURL(url)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.forward.app")
                        Text("Open")
                            .fontWeight(.bold)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.ph_hex("#007AFF").opacity(0.9))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("✕")
                        .foregroundColor(.white)
                        .font(.system(size: 18, weight: .bold))
                        .padding(10)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 40)
        }
    }
}

struct PDFWebView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.backgroundColor = .clear
        webView.isOpaque = false
        webView.scrollView.backgroundColor = .clear
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard let url = URL(string: urlString) else { return }
        webView.load(URLRequest(url: url))
    }
}

// MARK: - Image Preview

struct ImagePreviewScreen: View {
    let imageUrl: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.95)
                .ignoresSafeArea()

            ZoomableAsyncImage(urlString: imageUrl)
                .ignoresSafeArea()

            Button {
                dismiss()
            } label: {
                Text("✕")
                    .foregroundColor(.white)
                    .font(.system(size: 18, weight: .bold))
                    .padding(10)
            }
            .padding(.top, 40)
            .padding(.trailing, 20)
        }
    }
}

// MARK: - Zoomable Image

struct ZoomableAsyncImage: View {
    let urlString: String

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            AsyncImage(url: URL(string: urlString)) { phase in
                switch phase {
                case .empty:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = min(max(1.0, lastScale * value), 5.0)
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                }
                        )
                        .simultaneousGesture(
                            DragGesture()
                                .onChanged { value in
                                    offset = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                }
                                .onEnded { _ in
                                    lastOffset = offset
                                }
                        )
                case .failure:
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                @unknown default:
                    EmptyView()
                }
            }
        }
        .background(Color.black.opacity(0.001))
    }
}

// MARK: - Reusable Helpers

struct SmallPillButton: View {
    let title: String
    let isActive: Bool
    let activeColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .foregroundColor(isActive ? .white : Color.ph_hex("#444"))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(isActive ? activeColor : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isActive ? activeColor : Color.ph_hex("#DDDDDD"), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct SafeAreaViewContainer<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
    }
}

// MARK: - Color Hex Helper (non-colliding)

extension Color {
    // Unique factory to avoid redeclaration conflicts across the target
    static func ph_hex(_ hexString: String) -> Color {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)

        let r, g, b, a: Double
        switch cleaned.count {
        case 3:
            // RGB (12-bit)
            let r4 = (value >> 8) & 0xF
            let g4 = (value >> 4) & 0xF
            let b4 = value & 0xF
            r = Double(r4 * 17) / 255.0
            g = Double(g4 * 17) / 255.0
            b = Double(b4 * 17) / 255.0
            a = 1.0
        case 6:
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
            a = 1.0
        case 8:
            a = Double((value >> 24) & 0xFF) / 255.0
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        default:
            r = 0; g = 0; b = 0; a = 1.0
        }

        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        PropertyHistoryView(
            propertyId: "LAK_RES_001_LuxuryVilla",
            projectId: "DEMO_PROJECT",
            userDetails: nil
        )
        .navigationTitle("Property History")
        .navigationBarTitleDisplayMode(.inline)
    }
}
