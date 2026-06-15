import SwiftUI
import Network
import Combine

// MARK: - Models

struct WorkerEntry: Codable, Identifiable, Hashable {
    let id: Int
    let date: String
    let created_at: String
    let project_id: String
    let property_id: String
    let work_duration_type: String?
    let day_type: String?
    let hours_worked: Double
    let work_completed_sqft: Double
    let work_completed_cubic_meter: Double
    let remarks: String?
    let entry_type: String?
    let contractor_type: String?
    let num_workers: Int
    let skilled_count: Int
    let unskilled_count: Int
    let created_by_engineer_id: String?
    let created_by_engineer_name: String?
    let phase_name: String?
}

struct WorkerEntriesWorkerMeta: Codable, Hashable {
    let type: String
    let idValue: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case type
        case id
        case name
    }

    init(type: String, idValue: String, name: String) {
        self.type = type
        self.idValue = idValue
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""

        if let intID = try? c.decode(Int.self, forKey: .id) {
            idValue = String(intID)
        } else if let strID = try? c.decode(String.self, forKey: .id) {
            idValue = strID
        } else {
            idValue = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(idValue, forKey: .id)
        try c.encode(name, forKey: .name)
    }
}

struct WorkerEntriesPropertyMeta: Codable, Hashable {
    let id: String
    let name: String
}

struct WorkerEntriesResponse: Codable, Hashable {
    let property: WorkerEntriesPropertyMeta?
    let worker: WorkerEntriesWorkerMeta?
    let entries: [WorkerEntry]
}

private struct WECachePayload: Codable {
    let ts: TimeInterval
    let data: WorkerEntriesResponse
}

// MARK: - Network Monitor

@MainActor
final class WENetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "we.network.monitor")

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
final class WorkerEntriesViewModel: ObservableObject {
    enum DurationFilter: String, CaseIterable {
        case all, daily, hourly
    }

    @Published var data: WorkerEntriesResponse?
    @Published var entriesRaw: [WorkerEntry] = []
    @Published var loading = true
    @Published var refreshing = false
    @Published var error: String?
    @Published var searchText = ""
    @Published var filter: DurationFilter = .all

    let propertyId: String
    let projectId: String
    let workerType: String
    let workerId: String
    let workerName: String
    let userDetails: PWUserDetails?

    private let ttl: TimeInterval = 24 * 60 * 60
    private let baseURL = "https://test.datso.io"

    init(
        propertyId: String,
        projectId: String,
        workerType: String,
        workerId: String,
        workerName: String,
        userDetails: PWUserDetails?
    ) {
        self.propertyId = propertyId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.projectId = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.workerType = workerType.trimmingCharacters(in: .whitespacesAndNewlines)
        self.workerId = workerId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.workerName = workerName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userDetails = userDetails
    }

    private var cacheKey: String {
        "cache:workers:entries:v1:\(propertyId.lowercased()):\(workerType.lowercased()):\(workerId.lowercased())"
    }

    var displayWorkerTitle: String {
        let name = data?.worker?.name.isEmpty == false ? (data?.worker?.name ?? "") : workerName
        let idValue = data?.worker?.idValue.isEmpty == false ? (data?.worker?.idValue ?? "") : workerId
        let type = (data?.worker?.type.isEmpty == false ? (data?.worker?.type ?? "") : workerType).lowercased()
        return "\(name) (\(type == "labour" ? idValue : "C_\(idValue)"))"
    }

    var filteredEntries: [WorkerEntry] {
        var list = entriesRaw

        if filter != .all {
            list = list.filter { $0.work_duration_type == filter.rawValue }
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { entry in
                let haystack = [
                    entry.date,
                    entry.remarks ?? "",
                    entry.created_by_engineer_name ?? "",
                    entry.created_by_engineer_id ?? ""
                ]
                .joined(separator: " ")
                .lowercased()

                return haystack.contains(q)
            }
        }

        return list.sorted { $0.date > $1.date }
    }

    func loadInitial(isOnline: Bool) async {
        loading = true
        error = nil

        if !isOnline, let cached = loadCache() {
            data = cached
            entriesRaw = cached.entries
            loading = false
            return
        }

        do {
            let payload = try await fetchRemote()
            data = payload
            entriesRaw = payload.entries
            saveCache(payload)
        } catch {
            if let cached = loadCache() {
                data = cached
                entriesRaw = cached.entries
            } else {
                self.error = error.localizedDescription
            }
        }

        loading = false
    }

    func refresh(isOnline: Bool) async {
        refreshing = true
        error = nil
        defer { refreshing = false }

        if !isOnline {
            if let cached = loadCache() {
                data = cached
                entriesRaw = cached.entries
            } else {
                error = "No cached data available offline."
            }
            return
        }

        do {
            let payload = try await fetchRemote()
            data = payload
            entriesRaw = payload.entries
            saveCache(payload)
        } catch {
            if let cached = loadCache() {
                data = cached
                entriesRaw = cached.entries
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private func fetchRemote() async throws -> WorkerEntriesResponse {
        guard let url = URL(
            string: "\(baseURL)/property/\(propertyId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? propertyId)/workers/\(workerType.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? workerType)/\(workerId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? workerId)/entries"
        ) else {
            throw URLError(.badURL)
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(WorkerEntriesResponse.self, from: data)
    }

    private func saveCache(_ payload: WorkerEntriesResponse) {
        let wrapped = WECachePayload(ts: Date().timeIntervalSince1970, data: payload)
        guard let encoded = try? JSONEncoder().encode(wrapped) else { return }
        UserDefaults.standard.set(encoded, forKey: cacheKey)
    }

    private func loadCache() -> WorkerEntriesResponse? {
        guard let raw = UserDefaults.standard.data(forKey: cacheKey),
              let decoded = try? JSONDecoder().decode(WECachePayload.self, from: raw)
        else { return nil }

        if Date().timeIntervalSince1970 - decoded.ts > ttl {
            return nil
        }
        return decoded.data
    }
}

// MARK: - View

struct WorkerEntriesView: View {
    let propertyId: String
    let projectId: String
    let workerType: String
    let workerId: String
    let workerName: String
    let userDetails: PWUserDetails?
    var onBackToSection: ((Int) -> Void)? = nil

    @StateObject private var vm: WorkerEntriesViewModel
    @StateObject private var networkMonitor = WENetworkMonitor()

    @Environment(\.dismiss) private var dismiss

    init(
        propertyId: String,
        projectId: String,
        workerType: String,
        workerId: String,
        workerName: String,
        userDetails: PWUserDetails?,
        onBackToSection: ((Int) -> Void)? = nil
    ) {
        self.propertyId = propertyId
        self.projectId = projectId
        self.workerType = workerType
        self.workerId = workerId
        self.workerName = workerName
        self.userDetails = userDetails
        self.onBackToSection = onBackToSection
        _vm = StateObject(
            wrappedValue: WorkerEntriesViewModel(
                propertyId: propertyId,
                projectId: projectId,
                workerType: workerType,
                workerId: workerId,
                workerName: workerName,
                userDetails: userDetails
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if !networkMonitor.isOnline {
                Text("You’re offline. Showing cached entries.")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 122/255, green: 91/255, blue: 0))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color(red: 255/255, green: 244/255, blue: 204/255))
            }

            controls

            content
        }
        .background(Color(red: 243/255, green: 244/255, blue: 246/255).ignoresSafeArea())
        .task {
            await vm.loadInitial(isOnline: networkMonitor.isOnline)
        }
        .onChange(of: networkMonitor.isOnline) { online in
            if online {
                Task { await vm.refresh(isOnline: true) }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
            }

            Spacer()

            Text("Worker Entries")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))

            Spacer()

            Button {
                onBackToSection?(2)
            } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text(vm.displayWorkerTitle)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                .multilineTextAlignment(.center)
                .lineLimit(1)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(red: 123/255, green: 135/255, blue: 148/255))

                TextField("Search date, remarks, or engineer…", text: $vm.searchText)
                    .font(.system(size: 12))
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled(true)

                if !vm.searchText.isEmpty {
                    Button {
                        vm.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white)
            )

            HStack(spacing: 4) {
                ForEach(WorkerEntriesViewModel.DurationFilter.allCases, id: \.rawValue) { opt in
                    Button {
                        vm.filter = opt
                    } label: {
                        Text(title(for: opt))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(vm.filter == opt ? Color(red: 29/255, green: 78/255, blue: 216/255) : Color(red: 100/255, green: 116/255, blue: 139/255))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 999)
                                    .fill(vm.filter == opt ? Color(red: 238/255, green: 242/255, blue: 255/255) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 999)
                    .fill(Color.white)
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if vm.loading {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                Text("Loading entries…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        } else if let error = vm.error, vm.entriesRaw.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20))
                    .foregroundStyle(.red)
                Text(error)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding()
        } else if vm.filteredEntries.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Text("No entries.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(vm.filteredEntries) { entry in
                        entryCard(entry)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .refreshable {
                await vm.refresh(isOnline: networkMonitor.isOnline)
            }
        }
    }

    private func entryCard(_ e: WorkerEntry) -> some View {
        let isDaily = e.work_duration_type == "daily"

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(red: 241/255, green: 245/255, blue: 249/255))
                            .frame(width: 34, height: 34)

                        Image(systemName: isDaily ? "calendar" : "clock")
                            .font(.system(size: 14))
                            .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                    }

                    Text(formatDate(e.date))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                }

                Spacer()

                Text("\((e.work_duration_type ?? "").uppercased())\((e.day_type?.isEmpty == false ? " (\((e.day_type ?? "").uppercased()))" : ""))")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(red: 100/255, green: 116/255, blue: 139/255))
            }

            HStack(spacing: 8) {
                if let phase = e.phase_name, !phase.isEmpty {
                    chip(phase, bg: Color(red: 238/255, green: 242/255, blue: 255/255), fg: Color(red: 55/255, green: 48/255, blue: 163/255))
                }

                chip("Workers \(e.num_workers)")
                if e.skilled_count > 0 || e.unskilled_count > 0 {
                    chip("S \(e.skilled_count) / U \(e.unskilled_count)")
                }
                if let entryType = e.entry_type, !entryType.isEmpty {
                    chip(normalizeEntryType(entryType))
                }
                if let contractorType = e.contractor_type, !contractorType.isEmpty {
                    chip(contractorType)
                }
            }

            if let remarks = e.remarks, !remarks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("“\(remarks)”")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
            }

            HStack(spacing: 6) {
                Image(systemName: "person.circle")
                    .foregroundStyle(Color(red: 148/255, green: 163/255, blue: 184/255))
                Text((e.created_by_engineer_name?.isEmpty == false ? e.created_by_engineer_name! : (e.created_by_engineer_id ?? "—")))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(red: 148/255, green: 163/255, blue: 184/255))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 6)
    }

    private func chip(_ text: String, bg: Color = Color(red: 248/255, green: 250/255, blue: 252/255), fg: Color = Color(red: 51/255, green: 65/255, blue: 85/255)) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 999)
                    .fill(bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 999)
                    .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1)
            )
    }

    private func title(for filter: WorkerEntriesViewModel.DurationFilter) -> String {
        switch filter {
        case .all: return "ALL"
        case .daily: return "DAILY"
        case .hourly: return "HOURLY"
        }
    }

    private func formatDate(_ raw: String) -> String {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: raw) {
            let out = DateFormatter()
            out.dateFormat = "dd/MM/yyyy"
            return out.string(from: date)
        }

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        if let date = df.date(from: raw) {
            let out = DateFormatter()
            out.dateFormat = "dd/MM/yyyy"
            return out.string(from: date)
        }

        return raw
    }

    private func normalizeEntryType(_ input: String) -> String {
        let raw = input.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")

        if raw == "regular" { return "Regular" }
        if raw == "customer_add_on" { return "Customer Add-On" }
        if raw == "avenue_add_on" { return "Avenue Add-On" }
        return input
    }
}

#Preview {
    WorkerEntriesView(
        propertyId: "PROPERTY_001",
        projectId: "PROJECT_001",
        workerType: "labour",
        workerId: "123",
        workerName: "Ramesh",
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
