import SwiftUI
import Combine
import Network

#if os(iOS)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif


// MARK: - Color helpers (file-private to avoid collisions)

private extension Color {
    static var appGroupedBG: Color {
        #if os(iOS)
        Color(UIColor.systemGroupedBackground)
        #elseif os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color.white
        #endif
    }

    static var appSeparator: Color {
        #if os(iOS)
        Color(UIColor.systemGray4)
        #else
        Color.black.opacity(0.12)
        #endif
    }
}

// MARK: - Models

struct MasterItem: Identifiable, Hashable, Codable {
    let item_id: String?
    let fallback_id: String?
    let item_name: String
    let item_type: String
    let minimum_quantity: Double?
    let quantity: Double?

    var id: String { stableKey }

    var stableKey: String {
        if let item_id, !item_id.isEmpty { return "item:\(item_id)" }
        if let fallback_id, !fallback_id.isEmpty { return "item:\(fallback_id)" }
        let name = item_name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let type = item_type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "item:\(name)|\(type)"
    }
}

struct ItemTypeOption: Identifiable, Hashable, Codable {
    var id: String { key }
    let key: String
    let label: String
}

// MARK: - Private API types

private struct ItemsEnvelope: Decodable {
    let items: [APIItem]?
}

private struct APIItem: Decodable {
    let id: Int?
    let item_id: String?
    let item_name: String
    let item_type: String
    let minimum_quantity: Double?
    let quantity: Double?
}

private struct ItemTypesEnvelope: Decodable {
    let item_types: [String]?
}

private enum MasterCacheKeys {
    static let items      = "cache_masteritems_v2"
    static let itemTypes  = "cache_itemtypes_v2"
    static let lastSync   = "meta_lastsync_masteritems_v2"
}

// MARK: - ViewModel

@MainActor
final class MasterItemsViewModel: ObservableObject {
    @Published var items:           [MasterItem]       = []
    @Published var filteredItems:   [MasterItem]       = []
    @Published var searchQuery:     String             = ""
    @Published var selectedItemType: String            = "All"
    @Published var filterOptions:   [ItemTypeOption]   = [ItemTypeOption(key: "All", label: "All")]
    @Published var loading:         Bool               = true
    @Published var refreshing:      Bool               = false
    @Published var selectedItemsMap: [String: Bool]    = [:]
    @Published var lastSync:        String?            = nil

    private let baseURL = "https://test.datso.io"

    var anySelected: Bool { selectedItemsMap.values.contains(true) }

    var selectedItems: [MasterItem] {
        items.filter { selectedItemsMap[$0.stableKey] == true }
    }

    func onAppear(isOnline: Bool) async {
        await hydrateFromCache()
        if isOnline { await fetchAll() }
        else        { loading = false; applyFilters() }
    }

    func refresh(isOnline: Bool) async {
        refreshing = true
        defer { refreshing = false }
        if isOnline { await fetchAll() }
        else        { await hydrateFromCache(); applyFilters() }
    }

    func toggleSelection(for item: MasterItem) {
        let key = item.stableKey
        selectedItemsMap[key] = !(selectedItemsMap[key] ?? false)
    }

    func applyFilters() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let searched = items.filter { item in
            q.isEmpty || item.item_name.lowercased().contains(q) || item.item_type.lowercased().contains(q)
        }
        filteredItems = selectedItemType == "All"
            ? searched
            : searched.filter { $0.item_type == selectedItemType }
    }

    func fetchAll() async {
        loading = true
        defer { loading = false }
        // FIX: use sequential fetches instead of withTaskGroup to avoid
        // the "Task abort" that fires when concurrent tasks encounter errors
        await fetchItems()
        await fetchItemTypes()
        applyFilters()
    }

    private func fetchItems() async {
        guard let url = URL(string: "\(baseURL)/get-all-masteritems-new-non-paginated") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let apiItems = (try JSONDecoder().decode(ItemsEnvelope.self, from: data)).items ?? []
            let mapped = apiItems.enumerated().map { index, item in
                MasterItem(item_id: item.item_id,
                           fallback_id: item.id.map(String.init) ?? "fallback_\(index)",
                           item_name: item.item_name, item_type: item.item_type,
                           minimum_quantity: item.minimum_quantity, quantity: item.quantity)
            }
            self.items = mapped
            self.applyFilters()
            saveToCache(mapped, forKey: MasterCacheKeys.items)
            let now = ISO8601DateFormatter().string(from: Date())
            UserDefaults.standard.set(now, forKey: MasterCacheKeys.lastSync)
            self.lastSync = now
        } catch { /* keep cache */ }
    }

    private func fetchItemTypes() async {
        guard let url = URL(string: "\(baseURL)/get-all-item-types") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let raw = (try JSONDecoder().decode(ItemTypesEnvelope.self, from: data)).item_types ?? []
            let normalized = Array(
                Set(raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            ).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            let options = [ItemTypeOption(key: "All", label: "All")] + normalized.map { ItemTypeOption(key: $0, label: $0) }
            self.filterOptions = options
            saveToCache(options, forKey: MasterCacheKeys.itemTypes)
        } catch { /* keep existing */ }
    }

    private func hydrateFromCache() async {
        let cachedItems: [MasterItem]     = loadFromCache(forKey: MasterCacheKeys.items,     default: [])
        let cachedTypes: [ItemTypeOption] = loadFromCache(forKey: MasterCacheKeys.itemTypes, default: [ItemTypeOption(key: "All", label: "All")])
        if !cachedItems.isEmpty { self.items = cachedItems }
        if !cachedTypes.isEmpty { self.filterOptions = cachedTypes }
        self.lastSync = UserDefaults.standard.string(forKey: MasterCacheKeys.lastSync)
        self.applyFilters()
    }

    private func saveToCache<T: Codable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func loadFromCache<T: Codable>(forKey key: String, default def: T) -> T {
        guard let data = UserDefaults.standard.data(forKey: key) else { return def }
        return (try? JSONDecoder().decode(T.self, from: data)) ?? def
    }
}

// MARK: - View

struct MasterItemsView: View {
    let employeeCode:    String?
    let projectId:       String
    let propertyId:      String
    let propertyName:    String
    let projectLocation: String

    var onHome:         (() -> Void)? = nil
    var onFooterSelect: ((Int) -> Void)? = nil

    @StateObject private var vm           = MasterItemsViewModel()
    @StateObject private var connectivity = ConnectivityMonitor()
    @Environment(\.dismiss) private var dismiss

    @State private var goToMultiRequest = false
    @State private var selectedSection: Int = 3

    private let footerItems: [AppFooterNavItem] = [
        .init(id: 0, title: "Back",      iconName: "arrow-back-outline"),
        .init(id: 2, title: "Schedules", iconName: "calendar-outline"),
        .init(id: 3, title: "Inventory", iconName: "list-outline"),
        .init(id: 4, title: "Labour",    iconName: "people-outline"),
        .init(id: 5, title: "Documents", iconName: "document-text-outline"),
        .init(id: 7, title: "Review",    iconName: "construct-outline")
    ]

    // FIX: flexible init so both call sites compile:
    // • MasterItemsView(employeeCode: ...) from RequestedInventoryView (no project/property)
    // • MasterItemsView(employeeCode: ..., projectId: ..., ...) from PropertyHubView
    init(employeeCode: String?,
         projectId:       String? = nil,
         propertyId:      String? = nil,
         propertyName:    String? = nil,
         projectLocation: String? = nil,
         onHome:          (() -> Void)? = nil,
         onFooterSelect:  ((Int) -> Void)? = nil) {
        self.employeeCode    = employeeCode
        self.projectId       = projectId       ?? ""
        self.propertyId      = propertyId      ?? ""
        self.propertyName    = propertyName    ?? ""
        self.projectLocation = projectLocation ?? ""
        self.onHome          = onHome
        self.onFooterSelect  = onFooterSelect
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                searchAndActionRow

                if vm.loading && vm.items.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Loading items…")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.appGroupedBG)
                } else {
                    itemsGrid
                        .refreshable { await vm.refresh(isOnline: connectivity.isOnline) }
                }

                footerBar
            }
            .background(Color.appGroupedBG.ignoresSafeArea())
            .navigationBarBackButtonHidden(true)
            .navigationTitle("")
            .toolbar(.hidden, for: .navigationBar)
            .task { await vm.onAppear(isOnline: connectivity.isOnline) }
            .onChange(of: connectivity.isOnline) { online in
                Task {
                    if online { await vm.fetchAll() }
                    else      { await vm.onAppear(isOnline: false) }
                }
            }
            .onChange(of: vm.searchQuery)      { _ in vm.applyFilters() }
            .onChange(of: vm.selectedItemType) { _ in vm.applyFilters() }
            .navigationDestination(isPresented: $goToMultiRequest) {
                MultipleRequestMasterItemView(
                    employeeCode: employeeCode,
                    initialSelected: vm.selectedItems.map {
                        MultipleRequestMasterItemView.Item(
                            id:                 Int(abs($0.stableKey.hashValue)),
                            item_id:            $0.item_id ?? $0.fallback_id,
                            item_name:          $0.item_name,
                            item_type:          $0.item_type,
                            quantity:           Int(($0.quantity ?? 0).rounded()),
                            minimum_quantity:   Int(($0.minimum_quantity ?? 0).rounded()),
                            requested_quantity: ""
                        )
                    },
                    projectId:       projectId,
                    propertyId:      propertyId,
                    propertyName:    propertyName,
                    projectLocation: projectLocation
                )
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
                }
                Text("Property Master Items")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
            }
            Spacer()
            HStack(spacing: 8) {
                if !connectivity.isOnline {
                    HStack(spacing: 6) {
                        Image(systemName: "icloud.slash").font(.system(size: 13, weight: .semibold))
                        Text("Offline").font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(Color(red: 146/255, green: 64/255, blue: 14/255))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .fill(Color(red: 1.0, green: 251/255, blue: 235/255)))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(red: 245/255, green: 158/255, blue: 11/255), lineWidth: 1))
                }
                Button { onHome?() } label: {
                    Image(systemName: "house.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }

    // MARK: - Search + Action Row

    private var searchAndActionRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
                TextField("Search items by name or type", text: $vm.searchQuery)
                    .font(.system(size: 11))
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled(true)
                if !vm.searchQuery.isEmpty {
                    Button { vm.searchQuery = ""; vm.applyFilters() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color(red: 148/255, green: 163/255, blue: 184/255))
                    }
                }
            }
            .padding(.horizontal, 12).frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(Color(red: 238/255, green: 242/255, blue: 247/255)))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))

            Menu {
                Picker("Item Type", selection: $vm.selectedItemType) {
                    ForEach(vm.filterOptions) { option in Text(option.label).tag(option.key) }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 216/255, green: 216/255, blue: 219/255), lineWidth: 1))
            }

            Button {
                guard vm.anySelected else { return }
                goToMultiRequest = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(vm.anySelected
                        ? Color(red: 15/255, green: 23/255, blue: 42/255) : .gray)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 216/255, green: 216/255, blue: 219/255), lineWidth: 1))
                    .opacity(vm.anySelected ? 1.0 : 0.5)
            }
            .disabled(!vm.anySelected)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
        .background(Color.white)
    }

    // MARK: - Items Grid

    private var itemsGrid: some View {
        GeometryReader { geo in
            let cols = geo.size.width < 620 ? 1 : (geo.size.width < 980 ? 2 : 3)
            ScrollView {
                if vm.filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tray").font(.system(size: 28))
                            .foregroundStyle(Color(red: 148/255, green: 163/255, blue: 184/255))
                        Text("No items found").font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
                    }
                    .frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols),
                        spacing: 8
                    ) {
                        ForEach(vm.filteredItems) { item in
                            itemCard(item).onTapGesture { vm.toggleSelection(for: item) }
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 24)
                }
            }
        }
    }

    private func itemCard(_ item: MasterItem) -> some View {
        let checked = vm.selectedItemsMap[item.stableKey] == true
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(checked
                        ? Color(red: 37/255, green: 99/255, blue: 235/255)
                        : Color(red: 148/255, green: 163/255, blue: 184/255))

                Image(systemName: "cube.box").font(.system(size: 16))
                    .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
                    .padding(.top, 3)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.item_name)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .lineLimit(2)
                    (
                        Text(item.item_type).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
                        + Text("  Qty - ").font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
                        + Text(fmtNum(item.quantity)).font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                        + Text("  Min - ").font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
                        + Text(fmtNum(item.minimum_quantity)).font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                    )
                    .lineLimit(2)
                }
                Spacer()
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(checked ? Color(red: 241/255, green: 246/255, blue: 1.0) : .white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(
            checked ? Color(red: 37/255, green: 99/255, blue: 235/255)
                    : Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
        .padding(8)
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        AppFooterNav(
            items: footerItems,
            selectedSection: selectedSection,
            online: connectivity.isOnline,
            isDisabledOffline: { id in !connectivity.isOnline && (id == 5 || id == 7) },
            onSelect: { item in
                if item.id == 0 { dismiss(); return }
                guard !(connectivity.isOnline == false && (item.id == 5 || item.id == 7)) else { return }
                selectedSection = item.id
                onFooterSelect?(item.id)
            },
            colors: AppFooterNavColors(
                border:       Color(red: 229/255, green: 231/255, blue: 235/255),
                accent:       Color(red: 44/255,  green: 123/255, blue: 229/255),
                accentSoft:   Color(red: 232/255, green: 241/255, blue: 1.0),
                muted:        Color(red: 156/255, green: 163/255, blue: 175/255),
                disabledText: Color(red: 154/255, green: 160/255, blue: 166/255)
            )
        )
        .background(Color.white)
    }

    // MARK: - Helpers

    private func fmtNum(_ value: Double?) -> String {
        guard let value else { return "0" }
        return value.rounded() == value ? String(Int(value)) : String(format: "%.2f", value)
    }
}

// MARK: - Preview

#Preview {
    MasterItemsView(
        employeeCode:    "EMP_CON_004",
        projectId:       "PRJ_001",
        propertyId:      "PROP_001",
        propertyName:    "Sample Property",
        projectLocation: "Sample Location"
    )
}
