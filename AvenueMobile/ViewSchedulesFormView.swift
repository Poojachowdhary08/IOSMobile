import SwiftUI
import Combine
import Network

#if os(iOS)
import UIKit
#endif

// MARK: - Helpers

private func scheduleCacheKey(for propertyId: String) -> String {
    "schedules:property:\(propertyId)"
}

private func formatScheduleDate(_ value: String?) -> String {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }

    let isoFrac = ISO8601DateFormatter()
    isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]
    let df1 = DateFormatter(); df1.locale = Locale(identifier: "en_GB"); df1.dateFormat = "yyyy-MM-dd"
    let df2 = DateFormatter(); df2.locale = Locale(identifier: "en_GB"); df2.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

    let date = isoFrac.date(from: value) ?? iso.date(from: value) ?? df1.date(from: value) ?? df2.date(from: value)
    guard let date else { return value }

    let out = DateFormatter(); out.locale = Locale(identifier: "en_GB"); out.dateFormat = "dd MMM yyyy"
    return out.string(from: date)
}

private func formatScheduleRange(start: String?, end: String?) -> String {
    let a = formatScheduleDate(start)
    let b = formatScheduleDate(end)
    if a.isEmpty && b.isEmpty { return "-" }
    if !a.isEmpty && b.isEmpty { return a }
    if a.isEmpty && !b.isEmpty { return b }
    return "\(a) – \(b)"
}

private func normalizeScheduleStatus(_ raw: String?) -> ScheduleStatus? {
    guard let raw else { return nil }
    var s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    s = s.replacingOccurrences(of: "_", with: " ")
    s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    switch s {
    case "hold", "on hold":       return .onHold
    case "inprogress", "ongoing",
         "in progress":           return .inProgress
    case "complete", "completed": return .completed
    case "pending":               return .pending
    default:                      return nil
    }
}

// MARK: - Models

struct SchedulesUserDetails: Codable, Hashable {
    let first_name: String?
    let last_name: String?
    let employee_code: String?
}

enum ScheduleStatus: String, Codable, CaseIterable, Hashable {
    case pending    = "pending"
    case onHold     = "on hold"
    case inProgress = "in progress"
    case completed  = "completed"

    var displayLabel: String {
        switch self {
        case .pending:    return "NOT STARTED"
        case .onHold:     return "DELAYED"
        case .inProgress: return "IN PROGRESS"
        case .completed:  return "COMPLETED"
        }
    }

    var filterLabel: String {
        switch self {
        case .pending:    return "Not Started"
        case .onHold:     return "Delayed"
        case .inProgress: return "In Progress"
        case .completed:  return "Completed"
        }
    }

    var orderIndex: Int {
        switch self {
        case .inProgress: return 0
        case .pending:    return 1
        case .onHold:     return 2
        case .completed:  return 3
        }
    }

    var colors: (bg: Color, text: Color) {
        switch self {
        case .onHold:     return (Color(hex: "#FDE7EA"), Color(hex: "#E11D48"))
        case .pending:    return (Color(hex: "#EEE8FF"), Color(hex: "#6D28D9"))
        case .inProgress: return (Color(hex: "#FFE9D6"), Color(hex: "#F97316"))
        case .completed:  return (Color(hex: "#E7F7EE"), Color(hex: "#16A34A"))
        }
    }
}

enum ScheduleFilter: String, CaseIterable, Hashable, Identifiable {
    case all, pending, onHold, inProgress, completed
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all:        return "All"
        case .pending:    return "Not Started"
        case .onHold:     return "Delayed"
        case .inProgress: return "In Progress"
        case .completed:  return "Completed"
        }
    }

    var mappedStatus: ScheduleStatus? {
        switch self {
        case .all:        return nil
        case .pending:    return .pending
        case .onHold:     return .onHold
        case .inProgress: return .inProgress
        case .completed:  return .completed
        }
    }
}

struct ScheduleItem: Identifiable, Codable, Hashable {
    var id: Int { scheduleid }
    let scheduleid: Int
    let phasename: String
    let status: String
    let remarks: String
    let startdate: String
    let enddate: String
    let has_update_today: Bool

    var normalizedStatus: ScheduleStatus? { normalizeScheduleStatus(status) }
}

private struct RawScheduleEnvelope: Codable {
    let schedule: [RawScheduleDTO]?
    struct RawScheduleDTO: Codable {
        let scheduleid: Int?
        let phasename: String?
        let status: String?
        let remarks: String?
        let startdate: String?
        let enddate: String?
        let has_update_today: Bool?
    }
}

private struct CachedSchedulesPayload: Codable {
    let items: [ScheduleItem]
    let ts: String?
}

// MARK: - ViewModel

@MainActor
final class ViewSchedulesVM: ObservableObject {
    let propertyId: String

    @Published var allSchedules: [ScheduleItem] = []
    @Published var loading = true
    @Published var refreshing = false
    @Published var errorMsg: String?
    @Published var searchQuery = ""
    @Published var selectedFilter: ScheduleFilter = .all
    @Published var visibleCount = 12
    @Published var online = true
    @Published var lastSyncedAt: String?

    private let initialBatch  = 12
    private let loadMoreBatch = 12
    private var isFetching = false
    private var monitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "ViewSchedulesFormMonitor")

    init(propertyId: String) { self.propertyId = propertyId }
    deinit { monitor?.cancel() }

    func startNetworkMonitoring() {
        guard monitor == nil else { return }
        let mon = NWPathMonitor(); monitor = mon
        mon.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.online = (path.status == .satisfied) }
        }
        mon.start(queue: monitorQueue)
    }

    func initialize() async {
        startNetworkMonitoring()
        await refreshData(showLoader: true)
    }

    func refreshData(showLoader: Bool = true) async {
        guard !propertyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            loading = false; errorMsg = "Missing property ID."; return
        }
        guard !isFetching else { return }
        isFetching = true; errorMsg = nil
        if showLoader && !refreshing { loading = true }
        defer { loading = false; refreshing = false; isFetching = false }

        if !online {
            let cached = await loadFromCache()
            allSchedules = cached.items; lastSyncedAt = cached.ts; visibleCount = initialBatch
            return
        }

        let cached = await loadFromCache()
        if !cached.items.isEmpty {
            allSchedules = cached.items; lastSyncedAt = cached.ts; visibleCount = initialBatch
        }

        do {
            let url = URL(string: "https://test.datso.io/properties/\(propertyId)/schedule")!
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let decoded = try JSONDecoder().decode(RawScheduleEnvelope.self, from: data)
            let cleaned: [ScheduleItem] = (decoded.schedule ?? []).compactMap { raw in
                guard let scheduleid = raw.scheduleid,
                      let status = normalizeScheduleStatus(raw.status) else { return nil }
                return ScheduleItem(scheduleid: scheduleid,
                                    phasename: (raw.phasename ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                    status: status.rawValue,
                                    remarks: raw.remarks ?? "",
                                    startdate: raw.startdate ?? "",
                                    enddate: raw.enddate ?? "",
                                    has_update_today: raw.has_update_today ?? false)
            }
            allSchedules = cleaned; visibleCount = initialBatch
            await saveToCache(cleaned)
        } catch {
            let fallback = await loadFromCache()
            if !fallback.items.isEmpty {
                allSchedules = fallback.items; lastSyncedAt = fallback.ts; visibleCount = initialBatch
            } else {
                errorMsg = error.localizedDescription
            }
        }
    }

    func onPullToRefresh() async {
        guard online else { refreshing = false; return }
        refreshing = true
        await refreshData(showLoader: false)
    }

    func loadMoreIfNeeded(current item: ScheduleItem) {
        guard let last = dataToRender.last, last.id == item.id else { return }
        guard visibleCount < finalSchedules.count else { return }
        visibleCount = min(visibleCount + loadMoreBatch, finalSchedules.count)
    }

    var searched: [ScheduleItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allSchedules }
        return allSchedules.filter { $0.phasename.lowercased().contains(q) }
    }

    var filtered: [ScheduleItem] {
        guard let target = selectedFilter.mappedStatus else { return searched }
        return searched.filter { $0.normalizedStatus == target }
    }

    var finalSchedules: [ScheduleItem] {
        filtered.sorted { a, b in
            let ai = a.normalizedStatus?.orderIndex ?? 999
            let bi = b.normalizedStatus?.orderIndex ?? 999
            if ai != bi { return ai < bi }
            return a.phasename.localizedCaseInsensitiveCompare(b.phasename) == .orderedAscending
        }
    }

    var dataToRender: [ScheduleItem] { Array(finalSchedules.prefix(visibleCount)) }

    var counters: [ScheduleFilter: Int] {
        var counts: [ScheduleFilter: Int] = [.all: searched.count, .pending: 0, .onHold: 0, .inProgress: 0, .completed: 0]
        for s in searched {
            switch s.normalizedStatus {
            case .pending:    counts[.pending,    default: 0] += 1
            case .onHold:     counts[.onHold,     default: 0] += 1
            case .inProgress: counts[.inProgress, default: 0] += 1
            case .completed:  counts[.completed,  default: 0] += 1
            case nil: break
            }
        }
        return counts
    }

    private func loadFromCache() async -> CachedSchedulesPayload {
        do {
            guard let raw = UserDefaults.standard.string(forKey: scheduleCacheKey(for: propertyId)),
                  let data = raw.data(using: .utf8) else { return CachedSchedulesPayload(items: [], ts: nil) }
            return try JSONDecoder().decode(CachedSchedulesPayload.self, from: data)
        } catch { return CachedSchedulesPayload(items: [], ts: nil) }
    }

    private func saveToCache(_ items: [ScheduleItem]) async {
        let ts = ISO8601DateFormatter().string(from: Date())
        lastSyncedAt = ts
        let payload = CachedSchedulesPayload(items: items, ts: ts)
        if let data = try? JSONEncoder().encode(payload),
           let raw = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(raw, forKey: scheduleCacheKey(for: propertyId))
        }
    }
}

// MARK: - View

struct ViewSchedulesFormView: View {
    let propertyId: String
    let userDetails: SchedulesUserDetails
    // ADDED: callback that bubbles the chosen section id back up to PropertyHubView
    var onNavigateToSection: ((Int) -> Void)? = nil

    @StateObject private var vm: ViewSchedulesVM

    // ADDED: updated init to accept the new optional callback
    init(propertyId: String,
         userDetails: SchedulesUserDetails,
         onNavigateToSection: ((Int) -> Void)? = nil) {
        self.propertyId = propertyId
        self.userDetails = userDetails
        self.onNavigateToSection = onNavigateToSection
        _vm = StateObject(wrappedValue: ViewSchedulesVM(propertyId: propertyId))
    }

    var body: some View {
        SafeAreaViewContainer {
            Group {
                if vm.loading {
                    loadingView
                } else if let errorMsg = vm.errorMsg {
                    errorView(errorMsg)
                } else if vm.dataToRender.isEmpty {
                    emptyView
                } else {
                    schedulesList
                }
            }
            .background(Color(hex: "#F3F5F9"))
            .task { await vm.initialize() }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            Spacer()
            ProgressView()
            Text("Loading schedules…").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: "#475569"))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "#F3F5F9"))
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "exclamationmark.circle").font(.system(size: 22)).foregroundStyle(Color(hex: "#B91C1C"))
            Text(message).font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: "#991B1B"))
                .multilineTextAlignment(.center).padding(.horizontal, 20)
            Button { Task { await vm.refreshData(showLoader: true) } } label: {
                HStack(spacing: 6) { Image(systemName: "arrow.clockwise"); Text("Retry") }
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(hex: "#0EA5E9")).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "#F3F5F9"))
    }

    private var emptyView: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "sparkles").font(.system(size: 20)).foregroundStyle(Color(hex: "#64748B"))
            Text("No schedules match your filters").font(.system(size: 16, weight: .black)).foregroundStyle(Color(hex: "#0F172A"))
            Text("Try clearing the search or switching status.").font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(hex: "#475569")).multilineTextAlignment(.center)
            Button {
                vm.searchQuery = ""; vm.selectedFilter = .all; vm.visibleCount = 12
            } label: {
                Text("Clear Filters").font(.system(size: 14, weight: .black)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(hex: "#0EA5E9")).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.top, 8)
            Spacer()
        }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "#F3F5F9"))
    }

    private var schedulesList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                listHeader

                ForEach(vm.dataToRender) { item in
                    NavigationLink {
                        // Build the Schedule object and JSON
                        let scheduleObj = Schedule(
                            scheduleid: item.scheduleid,
                            phasename:  item.phasename,
                            status:     item.status,
                            remarks:    item.remarks,
                            startdate:  item.startdate,
                            enddate:    item.enddate,
                            property_id: propertyId,
                            task_id:    nil
                        )
                        let scheduleJSON: String = {
                            if let data = try? JSONEncoder().encode(scheduleObj),
                               let str  = String(data: data, encoding: .utf8) { return str }
                            return ""
                        }()

                        // CHANGED: pass onNavigateSection so TMF footer taps
                        // bubble the chosen section id back up to PropertyHubView
                        TaskManagementFormView(
                            params: TaskManagementFormRouteParams(
                                propertyId:       propertyId,
                                schedule_id:      String(item.scheduleid),
                                schedule:         scheduleJSON,
                                fromNotification: "0",
                                first_name:       userDetails.first_name,
                                last_name:        userDetails.last_name,
                                email:            nil,
                                job_title:        nil,
                                employee_code:    userDetails.employee_code,
                                phone_number:     nil,
                                projectId:        nil,
                                propertyName:     nil,
                                projectLocation:  nil
                            ),
                            onNavigateSection: { sectionId, _, _, _, _ in
                                // Fire the callback — PropertyHubView will switch tab
                                // and the NavigationStack will pop back automatically
                                // because goBackSafe() is called inside TMF right after.
                                onNavigateToSection?(sectionId)
                            }
                        )
                    } label: {
                        ScheduleCard(item: item)
                            .padding(.horizontal, 16)
                            .padding(.top, 5)
                    }
                    .buttonStyle(.plain)
                    .onAppear { vm.loadMoreIfNeeded(current: item) }
                }

                if vm.visibleCount < vm.finalSchedules.count {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading more…").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#64748B"))
                    }
                    .padding(.vertical, 16)
                }
            }
            .padding(.bottom, 28)
        }
        .refreshable { await vm.onPullToRefresh() }
        .background(Color(hex: "#F3F5F9"))
    }

    private var listHeader: some View {
        VStack(spacing: 0) {
            if !vm.online {
                offlineBanner.padding(.horizontal, 16).padding(.top, 10)
            } else {
                Color.clear.frame(height: 10)
            }

            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color(hex: "#94A3B8"))
                    TextField("Search…", text: $vm.searchQuery)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled(true)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(hex: "#0F172A"))
                        .onChange(of: vm.searchQuery) { _, _ in vm.visibleCount = 12 }
                    if !vm.searchQuery.isEmpty {
                        Button { vm.searchQuery = ""; vm.visibleCount = 12 } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color(hex: "#94A3B8"))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10).background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#E6EAF2"), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.04), radius: 14, x: 0, y: 6)
                .frame(maxWidth: .infinity)

                Menu {
                    ForEach(ScheduleFilter.allCases) { filter in
                        let count = vm.counters[filter, default: 0]
                        Button("\(filter.label) (\(count))") { vm.selectedFilter = filter; vm.visibleCount = 12 }
                    }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(vm.selectedFilter == .all ? Color(hex: "#F6F8FC") : Color(hex: "#EEF2F7"))
                            .frame(width: 34, height: 34)
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(vm.selectedFilter == .all ? Color(hex: "#E6EAF2") : Color(hex: "#D6DCE7"), lineWidth: 1))
                        Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(vm.selectedFilter == .all ? Color(hex: "#94A3B8") : Color(hex: "#0F172A"))
                    }
                    .frame(width: 40, height: 44)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
        }
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "icloud.slash").font(.system(size: 16)).foregroundStyle(Color(hex: "#7A5B00"))
            Text("You're offline").font(.system(size: 13, weight: .black)).foregroundStyle(Color(hex: "#7A5B00"))
            Spacer()
            if let ts = vm.lastSyncedAt, let date = ISO8601DateFormatter().date(from: ts) {
                Text("Last synced: \(date.formatted(date: .numeric, time: .shortened))")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: "#7A5B00"))
            } else {
                Text("No cache found").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: "#7A5B00"))
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12).background(Color(hex: "#FFF4CC"))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: "#FDE68A"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Card

private struct ScheduleCard: View {
    let item: ScheduleItem
    var body: some View {
        let status = item.normalizedStatus
        let pill = status?.colors ?? (Color(hex: "#EEF2F7"), Color(hex: "#334155"))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 8) {
                    Text(item.phasename.isEmpty ? "Untitled Phase" : item.phasename)
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#0F172A"))
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Circle().fill(item.has_update_today ? Color(hex: "#22C55E") : Color(hex: "#EF4444"))
                        .frame(width: 8, height: 8)
                }
                Text(status?.displayLabel ?? item.status.uppercased())
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(pill.1)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(pill.0)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 8) {
                Image(systemName: "calendar").font(.system(size: 16)).foregroundStyle(Color(hex: "#94A3B8"))
                Text(formatScheduleRange(start: item.startdate, end: item.enddate))
                    .font(.system(size: 13, weight: .black)).foregroundStyle(Color(hex: "#94A3B8"))
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 8).padding(.vertical, 8).background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#EDF1F7"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.06), radius: 18, x: 0, y: 8)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        ViewSchedulesFormView(
            propertyId: "DEMO_PROPERTY_ID",
            userDetails: SchedulesUserDetails(first_name: "Alex", last_name: "Doe", employee_code: "EMP123")
        )
    }
}
