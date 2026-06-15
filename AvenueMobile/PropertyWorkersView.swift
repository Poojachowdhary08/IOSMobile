import SwiftUI
import Network
import Combine

// MARK: - Models

struct PWUserDetails: Codable, Hashable {
    let email: String?
    let employee_code: String?
    let first_name: String?
    let last_name: String?
    let job_title: String?
    let phone_number: String?
}

struct WorkerItem: Codable, Identifiable, Hashable {
    let type: String
    let idRaw: String
    let name: String
    let phone: String
    let work_type: String?
    let payment_type: String?
    let entries: Int
    let total_hours: Double
    let total_sqft: Double
    let total_cubic_m: Double
    let full_days: Double
    let half_days: Double
    let daily_days: [String]
    let hourly_days: [String]
    let first_seen_date: String?
    let last_seen_date: String?
    let last_entry_at: String?
    let total_workers_reported: Int
    let skilled_sum: Int
    let unskilled_sum: Int
    let daily_days_count: Int
    let hourly_days_count: Int

    enum CodingKeys: String, CodingKey {
        case type, name, phone, work_type, payment_type, entries, total_hours, total_sqft,
             total_cubic_m, full_days, half_days, daily_days, hourly_days, first_seen_date,
             last_seen_date, last_entry_at, total_workers_reported, skilled_sum, unskilled_sum,
             daily_days_count, hourly_days_count, id
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        work_type = try c.decodeIfPresent(String.self, forKey: .work_type)
        payment_type = try c.decodeIfPresent(String.self, forKey: .payment_type)
        entries = try c.decodeIfPresent(Int.self, forKey: .entries) ?? 0
        total_hours = try c.decodeIfPresent(Double.self, forKey: .total_hours) ?? 0
        total_sqft = try c.decodeIfPresent(Double.self, forKey: .total_sqft) ?? 0
        total_cubic_m = try c.decodeIfPresent(Double.self, forKey: .total_cubic_m) ?? 0
        full_days = try c.decodeIfPresent(Double.self, forKey: .full_days) ?? 0
        half_days = try c.decodeIfPresent(Double.self, forKey: .half_days) ?? 0
        daily_days = try c.decodeIfPresent([String].self, forKey: .daily_days) ?? []
        hourly_days = try c.decodeIfPresent([String].self, forKey: .hourly_days) ?? []
        first_seen_date = try c.decodeIfPresent(String.self, forKey: .first_seen_date)
        last_seen_date = try c.decodeIfPresent(String.self, forKey: .last_seen_date)
        last_entry_at = try c.decodeIfPresent(String.self, forKey: .last_entry_at)
        total_workers_reported = try c.decodeIfPresent(Int.self, forKey: .total_workers_reported) ?? 0
        skilled_sum = try c.decodeIfPresent(Int.self, forKey: .skilled_sum) ?? 0
        unskilled_sum = try c.decodeIfPresent(Int.self, forKey: .unskilled_sum) ?? 0
        daily_days_count = try c.decodeIfPresent(Int.self, forKey: .daily_days_count) ?? 0
        hourly_days_count = try c.decodeIfPresent(Int.self, forKey: .hourly_days_count) ?? 0

        if let intID = try? c.decode(Int.self, forKey: .id) {
            idRaw = String(intID)
        } else if let strID = try? c.decode(String.self, forKey: .id) {
            idRaw = strID
        } else {
            idRaw = UUID().uuidString
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(name, forKey: .name)
        try c.encode(phone, forKey: .phone)
        try c.encodeIfPresent(work_type, forKey: .work_type)
        try c.encodeIfPresent(payment_type, forKey: .payment_type)
        try c.encode(entries, forKey: .entries)
        try c.encode(total_hours, forKey: .total_hours)
        try c.encode(total_sqft, forKey: .total_sqft)
        try c.encode(total_cubic_m, forKey: .total_cubic_m)
        try c.encode(full_days, forKey: .full_days)
        try c.encode(half_days, forKey: .half_days)
        try c.encode(daily_days, forKey: .daily_days)
        try c.encode(hourly_days, forKey: .hourly_days)
        try c.encodeIfPresent(first_seen_date, forKey: .first_seen_date)
        try c.encodeIfPresent(last_seen_date, forKey: .last_seen_date)
        try c.encodeIfPresent(last_entry_at, forKey: .last_entry_at)
        try c.encode(total_workers_reported, forKey: .total_workers_reported)
        try c.encode(skilled_sum, forKey: .skilled_sum)
        try c.encode(unskilled_sum, forKey: .unskilled_sum)
        try c.encode(daily_days_count, forKey: .daily_days_count)
        try c.encode(hourly_days_count, forKey: .hourly_days_count)
        try c.encode(idRaw, forKey: .id)
    }

    var id: String { "\(type):\(idRaw)" }
    var displayID: String { type == "contractor" ? "C_\(idRaw)" : idRaw }
}

struct WorkersPayload: Codable, Hashable {
    let property_id: String
    let property_name: String
    let total_unique_workers: Int?
    let total_labours: Int?
    let total_contractors: Int?
    let workers: [WorkerItem]?
    let labours: [WorkerItem]?
    let contractors: [WorkerItem]?
}

private struct PWCachePayload: Codable {
    let ts: TimeInterval
    let data: WorkersPayload
}

// MARK: - Network Monitor

@MainActor
final class PWNetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "pw.network.monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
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
final class PropertyWorkersViewModel: ObservableObject {
    enum Tab: String, CaseIterable {
        case all, labours, contractors
    }

    @Published var data: WorkersPayload?
    @Published var loading = true
    @Published var isRefreshing = false
    @Published var error: String?
    @Published var searchText = ""
    @Published var tab: Tab = .all

    let propertyId: String
    let projectId: String
    let userDetails: PWUserDetails?

    private let ttl: TimeInterval = 24 * 60 * 60
    private let baseURL = "https://test.datso.io"

    init(propertyId: String, projectId: String, userDetails: PWUserDetails?) {
        self.propertyId = propertyId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.projectId = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userDetails = userDetails
    }

    private var cacheKey: String {
        "cache:property:\(propertyId):workers:v1"
    }

    var allWorkers: [WorkerItem] {
        guard let data else { return [] }
        if let workers = data.workers, !workers.isEmpty {
            return workers
        }
        return (data.labours ?? []) + (data.contractors ?? [])
    }

    var filteredWorkers: [WorkerItem] {
        let pool: [WorkerItem]
        switch tab {
        case .all: pool = allWorkers
        case .labours: pool = allWorkers.filter { $0.type == "labour" }
        case .contractors: pool = allWorkers.filter { $0.type == "contractor" }
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return pool }

        return pool.filter {
            "\($0.name) \($0.idRaw) \($0.phone) \($0.work_type ?? "") \($0.payment_type ?? "")"
                .lowercased()
                .contains(q)
        }
    }

    func loadInitial(isOnline: Bool) async {
        loading = true
        error = nil

        if !isOnline {
            if let cached = loadCache() {
                data = cached
                loading = false
                return
            }
        }

        do {
            let payload = try await fetchRemote()
            data = payload
            saveCache(payload)
        } catch {
            if let cached = loadCache() {
                data = cached
            } else {
                self.error = error.localizedDescription
            }
        }

        loading = false
    }

    func refresh(isOnline: Bool) async {
        isRefreshing = true
        error = nil
        defer { isRefreshing = false }

        if !isOnline {
            if let cached = loadCache() {
                data = cached
            } else {
                error = "No cached data available offline."
            }
            return
        }

        do {
            let payload = try await fetchRemote()
            data = payload
            saveCache(payload)
        } catch {
            if let cached = loadCache() {
                data = cached
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private func fetchRemote() async throws -> WorkersPayload {
        guard let url = URL(string: "\(baseURL)/property/\(propertyId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? propertyId)/workers") else {
            throw URLError(.badURL)
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(WorkersPayload.self, from: data)
    }

    private func saveCache(_ payload: WorkersPayload) {
        let wrapped = PWCachePayload(ts: Date().timeIntervalSince1970, data: payload)
        guard let encoded = try? JSONEncoder().encode(wrapped) else { return }
        UserDefaults.standard.set(encoded, forKey: cacheKey)
    }

    private func loadCache() -> WorkersPayload? {
        guard let raw = UserDefaults.standard.data(forKey: cacheKey),
              let decoded = try? JSONDecoder().decode(PWCachePayload.self, from: raw)
        else { return nil }

        if Date().timeIntervalSince1970 - decoded.ts > ttl {
            return nil
        }
        return decoded.data
    }
}

// MARK: - View

struct PropertyWorkersView: View {
    let propertyId: String
    let projectId: String
    let userDetails: PWUserDetails?
    var onBackToSection: ((Int) -> Void)? = nil

    @StateObject private var vm: PropertyWorkersViewModel
    @StateObject private var networkMonitor = PWNetworkMonitor()

    // FIX: Use NavigationLink-compatible state instead of navigationDestination(item:)
    // which requires iOS 17 and crashes when nested inside another NavigationStack.
    @State private var selectedWorker: WorkerItem? = nil
    @State private var navigateToWorker = false

    @State private var showOfflineAlert = false
    @State private var showAddForm = false

    init(
        propertyId: String,
        projectId: String,
        userDetails: PWUserDetails?,
        onBackToSection: ((Int) -> Void)? = nil
    ) {
        self.propertyId = propertyId
        self.projectId = projectId
        self.userDetails = userDetails
        self.onBackToSection = onBackToSection
        _vm = StateObject(
            wrappedValue: PropertyWorkersViewModel(
                propertyId: propertyId,
                projectId: projectId,
                userDetails: userDetails
            )
        )
    }

    var body: some View {
        // FIX: Removed NavigationStack wrapper — this view lives inside
        // PropertyHubView's NavigationStack already. Nesting NavigationStacks
        // causes an abort crash on iOS.
        ZStack {
            // Hidden NavigationLink for programmatic push
            NavigationLink(
                isActive: $navigateToWorker,
                destination: {
                    if let worker = selectedWorker {
                        WorkerEntriesView(
                            propertyId: propertyId,
                            projectId: projectId,
                            workerType: worker.type,
                            workerId: worker.idRaw,
                            workerName: worker.name,
                            userDetails: userDetails,
                            onBackToSection: onBackToSection
                        )
                    } else {
                        EmptyView()
                    }
                },
                label: { EmptyView() }
            )
            .hidden()

            VStack(spacing: 0) {
                if !networkMonitor.isOnline {
                    Text("You're offline. Showing cached data.")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(red: 146/255, green: 64/255, blue: 14/255))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color(red: 254/255, green: 243/255, blue: 199/255))
                }

                searchRow
                    .padding(.horizontal, 8)
                    .padding(.top, 10)

                tabsRow
                    .padding(.horizontal, 8)
                    .padding(.top, 10)

                content
            }
            .background(Color(.systemGroupedBackground))
        }
        .fullScreenCover(isPresented: $showAddForm, onDismiss: {
            Task { await vm.refresh(isOnline: networkMonitor.isOnline) }
        }) {
            LabourDetailsFormView(
                projectId: projectId,
                propertyId: propertyId,
                userDetailsJSON: encodeUserDetailsJSON(userDetails),
                onBack: { showAddForm = false },
                onHome: {
                    showAddForm = false
                    onBackToSection?(0)
                }
            )
        }
        .task {
            await vm.loadInitial(isOnline: networkMonitor.isOnline)
        }
        .onChange(of: networkMonitor.isOnline) { online in
            if online {
                Task { await vm.refresh(isOnline: true) }
            }
        }
        .alert("Offline", isPresented: $showOfflineAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("You're offline. Connect to the internet to view worker entries.")
        }
    }

    // MARK: - Search Row

    private var searchRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))

                TextField("Search by name / id / phone / type", text: $vm.searchText)
                    .font(.system(size: 13))
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled(true)

                if !vm.searchText.isEmpty {
                    Button {
                        vm.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color(red: 148/255, green: 163/255, blue: 184/255))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
            )

            Button {
                showAddForm = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 44/255, green: 123/255, blue: 229/255))
                    )
            }
        }
    }

    // MARK: - Tabs Row

    private var tabsRow: some View {
        HStack(spacing: 8) {
            ForEach(PropertyWorkersViewModel.Tab.allCases, id: \.rawValue) { tab in
                Button {
                    vm.tab = tab
                } label: {
                    Text(title(for: tab))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(
                            vm.tab == tab
                                ? Color(red: 30/255, green: 58/255, blue: 138/255)
                                : Color(red: 51/255, green: 65/255, blue: 85/255)
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(
                                    vm.tab == tab
                                        ? Color(red: 238/255, green: 242/255, blue: 255/255)
                                        : Color.white
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(
                                    vm.tab == tab
                                        ? Color(red: 199/255, green: 210/255, blue: 254/255)
                                        : Color(red: 229/255, green: 231/255, blue: 235/255),
                                    lineWidth: 1
                                )
                        )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Button {
                Task { await vm.refresh(isOnline: networkMonitor.isOnline) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
                    )
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if vm.loading {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                Text("Loading workers…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        } else if let error = vm.error, vm.data == nil {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20))
                    .foregroundStyle(.red)
                Text("Failed to load: \(error)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    Task { await vm.refresh(isOnline: networkMonitor.isOnline) }
                } label: {
                    Text("Retry")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color(red: 44/255, green: 123/255, blue: 229/255))
                        )
                }
                Spacer()
            }
            .padding()
        } else if vm.filteredWorkers.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Text("No matches.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(vm.filteredWorkers) { worker in
                        workerCard(worker)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
            }
            .refreshable {
                await vm.refresh(isOnline: networkMonitor.isOnline)
            }
        }
    }

    // MARK: - Worker Card

    private func workerCard(_ worker: WorkerItem) -> some View {
        let isContractor = worker.type == "contractor"

        return Button {
            if !networkMonitor.isOnline {
                showOfflineAlert = true
                return
            }
            // FIX: Set worker first, then trigger navigation — avoids race condition
            selectedWorker = worker
            navigateToWorker = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    Text("\(worker.name) ")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                    +
                    Text("(\(worker.displayID))")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(Color(red: 71/255, green: 85/255, blue: 105/255))

                    Spacer()

                    Text(isContractor ? "CONTRACTOR" : "LABOUR")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 999)
                                .fill(
                                    isContractor
                                        ? Color(red: 243/255, green: 232/255, blue: 255/255)
                                        : Color(red: 230/255, green: 244/255, blue: 241/255)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 999)
                                .stroke(
                                    isContractor
                                        ? Color(red: 224/255, green: 195/255, blue: 252/255)
                                        : Color(red: 188/255, green: 227/255, blue: 220/255),
                                    lineWidth: 1
                                )
                        )
                }

                Text("\(worker.work_type ?? "—") • \(worker.payment_type ?? "—")")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color(red: 230/255, green: 234/255, blue: 242/255), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 3)
            .opacity(networkMonitor.isOnline ? 1.0 : 0.6)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func title(for tab: PropertyWorkersViewModel.Tab) -> String {
        switch tab {
        case .all: return "All"
        case .labours: return "Labours"
        case .contractors: return "Contractors"
        }
    }

    private func encodeUserDetailsJSON(_ details: PWUserDetails?) -> String? {
        guard let details else { return nil }
        if let data = try? JSONEncoder().encode(details),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return nil
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        PropertyWorkersView(
            propertyId: "PROPERTY_001",
            projectId: "PROJECT_001",
            userDetails: PWUserDetails(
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
