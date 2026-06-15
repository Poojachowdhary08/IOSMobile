import SwiftUI
import Network
import Combine

// MARK: - Input Models

public struct InventoryUserDetails: Codable, Hashable {
    public let email: String?
    public let employee_code: String?
    public let first_name: String?
    public let last_name: String?
    public let job_title: String?
    public let phone_number: String?

    public init(
        email: String? = nil,
        employee_code: String? = nil,
        first_name: String? = nil,
        last_name: String? = nil,
        job_title: String? = nil,
        phone_number: String? = nil
    ) {
        self.email = email
        self.employee_code = employee_code
        self.first_name = first_name
        self.last_name = last_name
        self.job_title = job_title
        self.phone_number = phone_number
    }
}

// MARK: - Request Models

public struct PropertyInventoryRequestItem: Codable, Identifiable, Hashable {
    public var id: String { request_id }

    public let request_id: String
    public let item_name: String?
    public let status: String?
    public let warehouse: String?
    public let requested_quantity: StringOrDouble?
    public let item_type: String?
    public let deli_date: String?
    public let created_at: String?
    public let phase_name: String?
    public let total_requested: Double?
    public let total_issued: Double?
    public let total_returned: Double?
    public let total_used: Double?
    public let project_name: String?
    public let property_name: String?
    public let canonical_project_name: String?
    public let canonical_property_name: String?
    public let engineer_name: String?

    public init(
        request_id: String,
        item_name: String? = nil,
        status: String? = nil,
        warehouse: String? = nil,
        requested_quantity: StringOrDouble? = nil,
        item_type: String? = nil,
        deli_date: String? = nil,
        created_at: String? = nil,
        phase_name: String? = nil,
        total_requested: Double? = nil,
        total_issued: Double? = nil,
        total_returned: Double? = nil,
        total_used: Double? = nil,
        project_name: String? = nil,
        property_name: String? = nil,
        canonical_project_name: String? = nil,
        canonical_property_name: String? = nil,
        engineer_name: String? = nil
    ) {
        self.request_id = request_id
        self.item_name = item_name
        self.status = status
        self.warehouse = warehouse
        self.requested_quantity = requested_quantity
        self.item_type = item_type
        self.deli_date = deli_date
        self.created_at = created_at
        self.phase_name = phase_name
        self.total_requested = total_requested
        self.total_issued = total_issued
        self.total_returned = total_returned
        self.total_used = total_used
        self.project_name = project_name
        self.property_name = property_name
        self.canonical_project_name = canonical_project_name
        self.canonical_property_name = canonical_property_name
        self.engineer_name = engineer_name
    }
}

public enum StringOrDouble: Codable, Hashable {
    case string(String)
    case double(Double)
    case int(Int)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let v = try? container.decode(Double.self) {
            self = .double(v)
            return
        }
        if let v = try? container.decode(Int.self) {
            self = .int(v)
            return
        }
        if let v = try? container.decode(String.self) {
            self = .string(v)
            return
        }
        throw DecodingError.typeMismatch(
            StringOrDouble.self,
            DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported type")
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        }
    }

    public var displayValue: String {
        switch self {
        case .string(let v):
            return v
        case .double(let v):
            if floor(v) == v { return String(Int(v)) }
            return String(v)
        case .int(let v):
            return String(v)
        }
    }
}

private struct PropertyInventoryRequestsEnvelope: Decodable {
    let requests: [PropertyInventoryRequestItem]?
}

private struct InventoryGateEnvelope: Decodable {
    let inventoryGate: InventoryGate?
}

private struct InventoryGate: Decodable {
    let locked: Bool?
    let message: String?
}

private struct PropertyInventoryCachePayload: Codable {
    let items: [PropertyInventoryRequestItem]
    let ts: String?
}

// MARK: - Constants

private enum PropertyInventoryConstants {
    static let apiBaseURL = "https://test.datso.io"
    static let iconColor = Color(invHex: "#94A3B8")
    static let primary = Color(invHex: "#2563EB")
}

// MARK: - Network Monitor

final class PropertyInventoryNetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "propertyinventory.network.monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isOnline = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}

// MARK: - ViewModel

@MainActor
final class PropertyInventoryViewModel: ObservableObject {
    @Published var requests: [PropertyInventoryRequestItem] = []
    @Published var loading: Bool = true
    @Published var error: String? = nil

    @Published var searchText: String = ""
    @Published var selectedStatus: String = ""
    @Published var selectedPhase: String = ""
    @Published var refreshing: Bool = false

    @Published var online: Bool = true
    @Published var lastSyncedAt: String? = nil

    @Published var invLocked: Bool = false
    @Published var invLockMessage: String = "Inventory Requests locked 🔒 — add a Labour entry (today or yesterday) to enable."

    private var isFetchingRequests = false
    private var isFetchingGate = false

    let propertyId: String
    let projectId: String
    let propertyName: String
    let projectLocation: String
    let userDetails: InventoryUserDetails

    init(
        propertyId: String,
        projectId: String,
        propertyName: String,
        projectLocation: String,
        userDetails: InventoryUserDetails
    ) {
        self.propertyId = propertyId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.projectId = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.propertyName = propertyName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.projectLocation = projectLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userDetails = userDetails
    }

    private var employeeCode: String {
        userDetails.employee_code ?? ""
    }

    private var cacheKey: String {
        "invreq:property:\(propertyId)"
    }

    var phaseOptions: [String] {
        let names = Set(
            requests.compactMap { raw in
                let value = (raw.phase_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
        )
        return names.sorted()
    }

    var visibleRequests: [PropertyInventoryRequestItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return requests.filter { r in
            let statusOk = selectedStatus.isEmpty || ((r.status ?? "") == selectedStatus)
            let phaseOk = selectedPhase.isEmpty || ((r.phase_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == selectedPhase)

            let searchOk: Bool
            if q.isEmpty {
                searchOk = true
            } else {
                let haystack = [
                    r.item_name ?? "",
                    r.status ?? "",
                    r.warehouse ?? "",
                    r.phase_name ?? ""
                ]
                .joined(separator: " ")
                .lowercased()
                searchOk = haystack.contains(q)
            }

            return statusOk && phaseOk && searchOk
        }
    }

    func setOnline(_ value: Bool) {
        online = value
    }

    func loadInitial() async {
        loading = true
        await fetchRequests()
        await fetchInventoryGate()
    }

    func refreshAll() async {
        if !online {
            refreshing = false
            return
        }
        refreshing = true
        await fetchRequests()
        await fetchInventoryGate()
        refreshing = false
    }

    func fetchInventoryGate() async {
        if employeeCode.isEmpty { return }
        if !online { return }
        if isFetchingGate { return }

        isFetchingGate = true
        defer { isFetchingGate = false }

        guard let url = URL(string: "\(PropertyInventoryConstants.apiBaseURL)/employees/\(employeeCode)/home-summary") else {
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return
            }

            let decoded = try JSONDecoder().decode(InventoryGateEnvelope.self, from: data)
            let locked = decoded.inventoryGate?.locked ?? false
            let message = decoded.inventoryGate?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
            invLocked = locked
            invLockMessage = (message?.isEmpty == false ? message! : "Inventory Requests locked 🔒 — add a Labour entry (today or yesterday) to enable.")
        } catch {
            // keep previous state
        }
    }

    func fetchRequests() async {
        if propertyId.isEmpty || isFetchingRequests { return }

        isFetchingRequests = true
        error = nil
        if !refreshing { loading = true }

        defer {
            loading = false
            refreshing = false
            isFetchingRequests = false
        }

        if !online {
            let cached = loadFromCache()
            requests = cached.items
            lastSyncedAt = cached.ts
            if cached.items.isEmpty {
                error = "no-data"
            }
            return
        }

        let cached = loadFromCache()
        if !cached.items.isEmpty {
            requests = cached.items
            lastSyncedAt = cached.ts
        }

        guard let url = URL(string: "\(PropertyInventoryConstants.apiBaseURL)/properties/\(propertyId)/requests") else {
            error = "Invalid URL"
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            guard (200..<300).contains(http.statusCode) else {
                throw NSError(domain: "PropertyInventory", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Server error (\(http.statusCode))"])
            }

            let decoded = try JSONDecoder().decode(PropertyInventoryRequestsEnvelope.self, from: data)
            let items = decoded.requests ?? []

            requests = items
            saveToCache(items: items)
            if items.isEmpty {
                error = "no-data"
            }
        } catch {
            let fallback = loadFromCache()
            if !fallback.items.isEmpty {
                requests = fallback.items
                lastSyncedAt = fallback.ts
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private func loadFromCache() -> (items: [PropertyInventoryRequestItem], ts: String?) {
        guard let raw = UserDefaults.standard.data(forKey: cacheKey) else {
            return ([], nil)
        }
        do {
            let decoded = try JSONDecoder().decode(PropertyInventoryCachePayload.self, from: raw)
            return (decoded.items, decoded.ts)
        } catch {
            return ([], nil)
        }
    }

    private func saveToCache(items: [PropertyInventoryRequestItem]) {
        let ts = ISO8601DateFormatter().string(from: Date())
        lastSyncedAt = ts
        let payload = PropertyInventoryCachePayload(items: items, ts: ts)
        do {
            let data = try JSONEncoder().encode(payload)
            UserDefaults.standard.set(data, forKey: cacheKey)
        } catch {
            // ignore cache failure
        }
    }
}

// MARK: - View

public struct PropertyInventoryView: View {
    @StateObject private var viewModel: PropertyInventoryViewModel
    @StateObject private var networkMonitor = PropertyInventoryNetworkMonitor()

    @State private var selectedRequest: PropertyInventoryRequestItem? = nil
    @State private var showAddPlaceholder = false
    @State private var showGateAlert = false
    @State private var offlineEditAlert = false

    public var onOpenRequest: ((PropertyInventoryRequestItem) -> Void)?
    public var onAddNew: ((String, String, InventoryUserDetails) -> Void)?

    public init(
        propertyId: String,
        projectId: String,
        propertyName: String,
        projectLocation: String,
        userDetails: InventoryUserDetails,
        onOpenRequest: ((PropertyInventoryRequestItem) -> Void)? = nil,
        onAddNew: ((String, String, InventoryUserDetails) -> Void)? = nil
    ) {
        _viewModel = StateObject(
            wrappedValue: PropertyInventoryViewModel(
                propertyId: propertyId,
                projectId: projectId,
                propertyName: propertyName,
                projectLocation: projectLocation,
                userDetails: userDetails
            )
        )
        self.onOpenRequest = onOpenRequest
        self.onAddNew = onAddNew
    }

    // ✅ FIX: Removed inner NavigationStack.
    // PropertyInventoryView is embedded inside PropertyHubView which already
    // owns a NavigationStack. Nesting two NavigationStacks causes a crash on
    // iOS 16+. All modifiers (.task, .alert, .fullScreenCover) are moved
    // directly onto the root ZStack instead.
    public var body: some View {
        ZStack {
            Color(invHex: "#F3F5F9").ignoresSafeArea()

            VStack(spacing: 0) {
                if !viewModel.online {
                    offlineBanner
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                }

                if viewModel.online && viewModel.invLocked {
                    gateBanner
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                }

                headerRow
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                contentView
                    .padding(.top, 12)
            }
        }
        .task {
            viewModel.setOnline(networkMonitor.isOnline)
            await viewModel.loadInitial()
        }
        .onReceive(networkMonitor.$isOnline) { isOnline in
            viewModel.setOnline(isOnline)
            Task {
                if isOnline {
                    await viewModel.fetchRequests()
                    await viewModel.fetchInventoryGate()
                } else {
                    await viewModel.fetchRequests()
                }
            }
        }
        .alert("Inventory Requests Locked 🔒", isPresented: $showGateAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.invLockMessage)
        }
        .alert("You're offline", isPresented: $offlineEditAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("")
        }
        .fullScreenCover(item: $selectedRequest) { req in
            let editReq = EditInventoryRequest(
                request_id: req.request_id,
                item_name: req.item_name,
                status: req.status,
                warehouse: req.warehouse,
                requested_quantity: toDouble(req.requested_quantity),
                project_name: req.project_name,
                item_type: req.item_type,
                property_name: req.property_name,
                p_req_id: nil,
                deli_date: req.deli_date,
                created_at: req.created_at,
                total_requested: req.total_requested,
                total_issued: req.total_issued,
                total_returned: req.total_returned,
                total_used: req.total_used
            )

            EditDeleteInventoryView(
                employeeCode: viewModel.userDetails.employee_code ?? "",
                request: editReq
            )
        }
        .fullScreenCover(isPresented: $showAddPlaceholder) {
            MasterItemsView(
                employeeCode: viewModel.userDetails.employee_code,
                projectId: viewModel.projectId,
                propertyId: viewModel.propertyId,
                propertyName: viewModel.propertyName,
                projectLocation: viewModel.projectLocation
            )
        }
    }

    // MARK: - Banners

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "icloud.slash")
                .foregroundColor(Color(invHex: "#7A5B00"))
                .font(.system(size: 14, weight: .semibold))

            Text("You're offline")
                .font(.system(size: 13, weight: .black))
                .foregroundColor(Color(invHex: "#7A5B00"))

            Spacer()

            Text(lastSyncedText)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color(invHex: "#7A5B00"))
                .lineLimit(1)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Color(invHex: "#FFF4CC"))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(invHex: "#FDE68A"), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var gateBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .foregroundColor(Color(invHex: "#7A5B00"))
                .font(.system(size: 14, weight: .semibold))

            Text(viewModel.invLockMessage)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(invHex: "#7A5B00"))
                .lineLimit(2)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Color(invHex: "#FFF4CC"))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(invHex: "#FDE68A"), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Header Row

    private var headerRow: some View {
        HStack(spacing: 10) {
            searchBar

            Menu {
                Button("ALL") { viewModel.selectedStatus = "" }
                Button("REQUESTED") { viewModel.selectedStatus = "requested" }
                Button("RAISED") { viewModel.selectedStatus = "raised" }
                Button("ISSUED") { viewModel.selectedStatus = "issued" }
                Button("REJECTED") { viewModel.selectedStatus = "rejected" }
            } label: {
                filterButton(
                    systemName: "line.3.horizontal.decrease",
                    isActive: !viewModel.selectedStatus.isEmpty
                )
            }

            Menu {
                Button("ALL PHASES") { viewModel.selectedPhase = "" }
                ForEach(viewModel.phaseOptions, id: \.self) { phase in
                    Button(phase) { viewModel.selectedPhase = phase }
                }
            } label: {
                filterButton(
                    systemName: "arrow.triangle.branch",
                    isActive: !viewModel.selectedPhase.isEmpty
                )
            }

            Button {
                handleAddPress()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(PropertyInventoryConstants.primary)
                        .frame(width: 40, height: 40)

                    Image(systemName: "plus")
                        .foregroundColor(.white)
                        .font(.system(size: 20, weight: .bold))
                }
            }
            .opacity(viewModel.invLocked ? 0.5 : 1.0)
            .disabled(false)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(PropertyInventoryConstants.iconColor)
                .font(.system(size: 16, weight: .semibold))

            TextField("Search Inventories", text: $viewModel.searchText)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(invHex: "#0F172A"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(invHex: "#F6F8FC"))
                            .frame(width: 34, height: 34)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color(invHex: "#E6EAF2"), lineWidth: 1)
                            )

                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(PropertyInventoryConstants.iconColor)
                            .font(.system(size: 16))
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(invHex: "#E6EAF2"), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.04), radius: 14, x: 0, y: 6)
    }

    // MARK: - Content

    private var contentView: some View {
        Group {
            if viewModel.loading {
                ScrollView {
                    VStack(spacing: 14) {
                        PropertyInventorySkeletonCard()
                        PropertyInventorySkeletonCard()
                        PropertyInventorySkeletonCard()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                }
            } else if viewModel.error == "no-data" {
                emptyState(
                    icon: "archivebox",
                    title: "No requests yet",
                    subtitle: "Tap + to create a new request."
                )
            } else if let error = viewModel.error {
                errorState(error)
            } else if viewModel.visibleRequests.isEmpty {
                emptyState(
                    icon: "magnifyingglass",
                    title: "No matching results",
                    subtitle: "Try another search or clear filters."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(Array(viewModel.visibleRequests.enumerated()), id: \.element.request_id) { index, request in
                            Button {
                                handleCardPress(request)
                            } label: {
                                PropertyInventoryRequestCard(
                                    request: request,
                                    isOnline: viewModel.online
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 80)
                    .padding(.top, 2)
                }
                .refreshable {
                    await viewModel.refreshAll()
                }
            }
        }
    }

    // MARK: - Reusable Components

    private func filterButton(systemName: String, isActive: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(isActive ? Color(invHex: "#F1F5FF") : .white)
                .frame(width: 40, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(isActive ? Color(invHex: "#C7DCFF") : Color(invHex: "#E6EAF2"), lineWidth: 1)
                )

            Image(systemName: systemName)
                .foregroundColor(PropertyInventoryConstants.iconColor)
                .font(.system(size: 17, weight: .semibold))
        }
        .shadow(color: .black.opacity(0.04), radius: 14, x: 0, y: 6)
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Spacer()

            Image(systemName: icon)
                .font(.system(size: 34, weight: .medium))
                .foregroundColor(PropertyInventoryConstants.iconColor)

            Text(title)
                .font(.system(size: 16, weight: .black))
                .foregroundColor(Color(invHex: "#0F172A"))

            Text(subtitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color(invHex: "#64748B"))
                .multilineTextAlignment(.center)

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 10) {
            Spacer()

            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .medium))
                .foregroundColor(Color(invHex: "#B91C1C"))

            Text("Couldn't load requests")
                .font(.system(size: 16, weight: .black))
                .foregroundColor(Color(invHex: "#991B1B"))

            Text(message)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color(invHex: "#7F1D1D"))
                .multilineTextAlignment(.center)

            Button {
                Task { await viewModel.fetchRequests() }
            } label: {
                Text("Retry")
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(invHex: "#0F172A"))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Computed Properties

    private var lastSyncedText: String {
        guard let ts = viewModel.lastSyncedAt else { return "No cache found" }
        if let date = ISO8601DateFormatter().date(from: ts) {
            return "Last synced: \(date.formatted(date: .abbreviated, time: .shortened))"
        }
        return "Last synced: \(ts)"
    }

    // MARK: - Actions

    private func handleAddPress() {
        if viewModel.invLocked {
            showGateAlert = true
            return
        }

        if let onAddNew {
            onAddNew(viewModel.projectId, viewModel.propertyId, viewModel.userDetails)
        } else {
            showAddPlaceholder = true
        }
    }

    private func handleCardPress(_ request: PropertyInventoryRequestItem) {
        if !viewModel.online {
            offlineEditAlert = true
            return
        }

        if let onOpenRequest {
            onOpenRequest(request)
        } else {
            selectedRequest = request
        }
    }

    private func toDouble(_ v: StringOrDouble?) -> Double? {
        guard let v else { return nil }
        switch v {
        case .double(let d): return d
        case .int(let i): return Double(i)
        case .string(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(trimmed)
        }
    }
}

// MARK: - Card

private struct PropertyInventoryRequestCard: View {
    let request: PropertyInventoryRequestItem
    let isOnline: Bool

    var body: some View {
        let pill = getStatusPill(request.status ?? "")
        let qty = formattedQty(request.requested_quantity)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(request.item_name?.isEmpty == false ? (request.item_name ?? "") : "No Item Name")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(invHex: "#0F172A"))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text((request.status ?? "NO STATUS").uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(pill.text)
                    .tracking(0.7)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(pill.bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(pill.border, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(minWidth: 110)
            }

            HStack(spacing: 0) {
                metaItem(icon: "cube", text: "Qty: ", strongText: qty)
                separator
                metaItem(icon: "arrow.triangle.branch", text: request.phase_name ?? "—", strongText: nil)
                separator
                metaItem(icon: "house", text: "WHS ", strongText: request.warehouse ?? "—")
            }
            .padding(.top, 12)

            if !isOnline {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(invHex: "#334155"))

                    Text("Go online to edit/delete")
                        .font(.system(size: 12, weight: .black))
                        .foregroundColor(Color(invHex: "#334155"))

                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(invHex: "#F8FAFC"))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color(invHex: "#D6DCE7"), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(invHex: "#EDF1F7"), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.06), radius: 18, x: 0, y: 8)
        .opacity(isOnline ? 1.0 : 0.6)
    }

    private var separator: some View {
        Rectangle()
            .fill(Color(invHex: "#E6EAF2"))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 10)
    }

    private func metaItem(icon: String, text: String, strongText: String?) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(PropertyInventoryConstants.iconColor)

            if let strongText {
                (
                    Text(text)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color(invHex: "#64748B"))
                    +
                    Text(strongText)
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(Color(invHex: "#0F172A"))
                )
                .lineLimit(1)
            } else {
                Text(text)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(invHex: "#64748B"))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formattedQty(_ value: StringOrDouble?) -> String {
        let raw = value?.displayValue ?? "-"
        if raw.count == 1, raw != "-" {
            return "0\(raw)"
        }
        return raw
    }

    private func getStatusPill(_ status: String) -> (bg: Color, border: Color, text: Color) {
        switch status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "requested":
            return (Color(invHex: "#E6F0FF"), Color(invHex: "#C7DCFF"), Color(invHex: "#1D4ED8"))
        case "raised":
            return (Color(invHex: "#EEF2F7"), Color(invHex: "#D7DFEA"), Color(invHex: "#334155"))
        case "issued":
            return (Color(invHex: "#FFF3EA"), Color(invHex: "#FED7AA"), Color(invHex: "#C2410C"))
        case "rejected":
            return (Color(invHex: "#FDEBEC"), Color(invHex: "#FECACA"), Color(invHex: "#991B1B"))
        default:
            return (Color(invHex: "#EEF0FF"), Color(invHex: "#D9DDFC"), Color(invHex: "#4338CA"))
        }
    }
}

// MARK: - Skeleton

private struct PropertyInventorySkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(height: 18)

                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(width: 120, height: 30)
            }

            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(height: 14)

                Rectangle()
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(width: 1, height: 18)

                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(height: 14)

                Rectangle()
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(width: 1, height: 18)

                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(invHex: "#E5E7EB"))
                    .frame(height: 14)
            }
        }
        .padding(16)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(invHex: "#EDF1F7"), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Color Helper

private extension Color {
    init(invHex: String) {
        let hex = invHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (
                255,
                ((int >> 8) & 0xF) * 17,
                ((int >> 4) & 0xF) * 17,
                (int & 0xF) * 17
            )
        case 6:
            (a, r, g, b) = (
                255,
                (int >> 16) & 0xFF,
                (int >> 8) & 0xFF,
                int & 0xFF
            )
        case 8:
            (a, r, g, b) = (
                (int >> 24) & 0xFF,
                (int >> 16) & 0xFF,
                (int >> 8) & 0xFF,
                int & 0xFF
            )
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        PropertyInventoryView(
            propertyId: "PROPERTY_001",
            projectId: "PROJECT_001",
            propertyName: "Sample Property",
            projectLocation: "Sample Location",
            userDetails: InventoryUserDetails(
                email: "test@datso.io",
                employee_code: "EMP001",
                first_name: "Jaswanth",
                last_name: "Datso",
                job_title: "Engineer",
                phone_number: "9999999999"
            )
        )
    }
}
