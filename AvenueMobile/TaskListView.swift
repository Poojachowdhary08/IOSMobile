import SwiftUI
import Combine
import Network

#if os(iOS)
import UIKit
#endif

// MARK: - Cross-platform helpers

extension Color {
    static var pageBG: Color {
        #if os(iOS)
        return Color(UIColor.systemGroupedBackground)
        #else
        return Color.gray.opacity(0.08)
        #endif
    }
}

// MARK: - Reusable UI

struct SearchField: View {
    @Binding var text: String
    var placeholder: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(placeholder, text: $text)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled(true)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }
}

enum TaskStatus: Hashable {
    case all
    case inProgress
    case pending
    case onHold
    case completed
    case other(String)

    init(raw: String?) {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch s {
        case "in progress", "inprogress", "progress":
            self = .inProgress
        case "pending":
            self = .pending
        case "on hold", "on_hold", "hold":
            self = .onHold
        case "completed", "complete":
            self = .completed
        case "", "-":
            self = .other("-")
        default:
            self = .other(raw ?? "-")
        }
    }

    var label: String {
        switch self {
        case .all: return "ALL"
        case .inProgress: return "IN PROGRESS"
        case .pending: return "PENDING"
        case .onHold: return "ON HOLD"
        case .completed: return "COMPLETED"
        case .other(let s): return s.uppercased()
        }
    }

    var normalizedKey: String {
        switch self {
        case .all: return "all"
        case .inProgress: return "in progress"
        case .pending: return "pending"
        case .onHold: return "on hold"
        case .completed: return "completed"
        case .other(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }

    var colors: (bg: Color, fg: Color, stroke: Color) {
        switch self {
        case .completed:
            return (Color.green.opacity(0.18), Color.green.opacity(0.9), Color.green.opacity(0.35))
        case .inProgress:
            return (Color.orange.opacity(0.18), Color.orange.opacity(0.9), Color.orange.opacity(0.35))
        case .pending:
            return (Color.red.opacity(0.12), Color.red.opacity(0.85), Color.red.opacity(0.35))
        case .onHold:
            return (Color.gray.opacity(0.18), Color.gray.opacity(0.9), Color.gray.opacity(0.35))
        case .all, .other:
            return (Color.blue.opacity(0.12), Color.blue.opacity(0.9), Color.blue.opacity(0.35))
        }
    }

    static var presetFilters: [TaskStatus] {
        [.all, .inProgress, .pending, .onHold, .completed]
    }
}

struct StatusPill: View {
    let status: TaskStatus
    let showDot: Bool
    let dotColor: Color?

    init(status: TaskStatus, showDot: Bool = false, dotColor: Color? = nil) {
        self.status = status
        self.showDot = showDot
        self.dotColor = dotColor
    }

    var body: some View {
        let c = status.colors
        HStack(spacing: 6) {
            if showDot, let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
            }

            Text(status.label)
                .font(.system(size: 9, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(c.fg)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(c.bg))
        .overlay(Capsule().stroke(c.stroke, lineWidth: 1.2))
    }
}

struct HeaderIconButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(red: 243/255, green: 244/255, blue: 246/255))
                    .frame(width: 40, height: 40)

                Image(systemName: systemName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Models

struct EmbeddedEmployeeSwift: Codable, Hashable {
    let first_name: String?
    let last_name: String?
    let employee_code: String?
    let email: String?
    let job_title: String?
    let phone_number: String?
}

struct TasksEnvelope: Codable {
    let success: Bool?
    let assigned_properties_count: Int?
    let assigned_properties: [AssignedProperty]?
    let count: Int?
    let tasks: [ApiTask]?
}

struct AssignedProperty: Codable, Identifiable, Hashable {
    let property_id: String?
    let property_name: String?
    let project_id: String?
    let project_name: String?
    let property_project_label: String?
    let task_count: Int?

    var id: String {
        if let property_id, !property_id.isEmpty { return property_id }
        if let property_project_label, !property_project_label.isEmpty { return property_project_label }
        return UUID().uuidString
    }
}

struct ApiTask: Codable, Identifiable, Hashable {
    let project_id: String?
    let project_name: String?
    let property_id: String?
    let property_name: String?
    let schedule_id: Int?
    let schedule_phase_name: String?
    let schedule_start: String?
    let schedule_end: String?
    let schedule_status: String?
    let schedule_remarks: String?
    let task_id: Int?
    let task_name: String?
    let task_end_date: String?
    let has_update_today: Bool?

    var id: String {
        "\(schedule_id ?? -1)-\(task_id ?? -1)-\(property_id ?? "no-property")"
    }

    var normalizedStatus: TaskStatus { TaskStatus(raw: schedule_status) }

    var projectPropertyLabel: String {
        let prop = (property_name ?? "").isEmpty ? "—" : (property_name ?? "—")
        let proj = (project_name ?? "").isEmpty ? "—" : (project_name ?? "—")
        return "\(prop) - \(proj)"
    }

    var displayTitle: String {
        let phase = (schedule_phase_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !phase.isEmpty { return phase }

        let task = (task_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !task.isEmpty { return task }

        return "Untitled Task"
    }

    var isInProgress: Bool {
        normalizedStatus.normalizedKey == "in progress"
    }
}

struct CachedTasksPayload: Codable {
    let tasks: [ApiTask]
    let assignedProps: [AssignedProperty]
    let assignedCount: Int
    let lastSyncedAt: TimeInterval
}

// MARK: - Service

enum TaskService {
    static let base = "https://test.datso.io"

    static func fetch(employeeCode: String, page: Int, pageSize: Int, search: String) async throws -> TasksEnvelope {
        var comps = URLComponents(string: "\(base)/employee-property-tasks/\(employeeCode)")!
        var items: [URLQueryItem] = [
            .init(name: "page", value: String(page)),
            .init(name: "page_size", value: String(pageSize))
        ]

        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(.init(name: "search", value: search.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        comps.queryItems = items

        let (data, resp) = try await URLSession.shared.data(from: comps.url!)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        return try JSONDecoder().decode(TasksEnvelope.self, from: data)
    }

    static func sendTaskUpdate(
        task: ApiTask,
        updateText: String,
        employee: EmbeddedEmployeeSwift
    ) async throws {
        let employeeCode = employee.employee_code ?? ""
        let firstName = employee.first_name ?? ""
        let lastName = employee.last_name ?? ""
        let fullName = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines)
        let engineerName = firstName.isEmpty ? (fullName.isEmpty ? employeeCode : fullName) : firstName

        guard let taskId = task.task_id,
              let scheduleId = task.schedule_id,
              let propertyId = task.property_id else {
            throw NSError(domain: "TaskUpdate", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing task identifiers"])
        }

        let requestId = "req_task_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6))"

        let headers = [
            "x-request-id": requestId,
            "x-engineer-name": firstName.isEmpty ? "Unknown Engineer" : firstName,
            "x-employee-code": employeeCode,
            "x-app-version": "swiftui-1.0.0"
        ]

        var formComponents = URLComponents()
        formComponents.queryItems = [
            URLQueryItem(name: "task_id", value: String(taskId)),
            URLQueryItem(name: "property_id", value: propertyId),
            URLQueryItem(name: "schedule_id", value: String(scheduleId)),
            URLQueryItem(name: "engineer_name", value: firstName),
            URLQueryItem(name: "update_text", value: updateText),
            URLQueryItem(name: "employee_code", value: employeeCode)
        ]

        var req1 = URLRequest(url: URL(string: "\(TaskService.base)/task-updates")!)
        req1.httpMethod = "POST"
        req1.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        headers.forEach { req1.setValue($0.value, forHTTPHeaderField: $0.key) }
        req1.httpBody = formComponents.percentEncodedQuery?.data(using: .utf8)

        let (_, resp1) = try await URLSession.shared.data(for: req1)
        guard let http1 = resp1 as? HTTPURLResponse, (200..<300).contains(http1.statusCode) else {
            throw NSError(domain: "TaskUpdate", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to save task update"])
        }

        let messageText = [
            "📌 Update for \"\(task.schedule_phase_name ?? "")\"",
            "",
            "🟡 Status: *\((task.schedule_status ?? "").lowercased())*",
            "📅 Start: *\(toYMD(task.schedule_start))*",
            "📅 End: *\(toYMD(task.schedule_end))*",
            "📝 Note: \(updateText)"
        ].joined(separator: "\n")

        let boundary = "Boundary-\(UUID().uuidString)"
        var req2 = URLRequest(url: URL(string: "\(TaskService.base)/property-chat/send")!)
        req2.httpMethod = "POST"
        req2.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        headers.forEach { req2.setValue($0.value, forHTTPHeaderField: $0.key) }

        let fields: [String: String] = [
            "type": "new_message",
            "property_id": propertyId,
            "employee_code": employeeCode,
            "engineer_name": engineerName,
            "message_text": messageText,
            "visible_to_clients": "false",
            "linked_ticket_id": ""
        ]

        req2.httpBody = createMultipartBody(fields: fields, boundary: boundary)

        let (_, resp2) = try await URLSession.shared.data(for: req2)
        guard let http2 = resp2 as? HTTPURLResponse, (200..<300).contains(http2.statusCode) else {
            throw NSError(domain: "TaskUpdate", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to send chat update"])
        }
    }

    static func createMultipartBody(fields: [String: String], boundary: String) -> Data {
        var body = Data()

        for (key, value) in fields {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }
}

// MARK: - Helpers

func normalize(_ value: String?) -> String {
    (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

func toYMD(_ value: String?) -> String {
    guard let value, !value.isEmpty else {
        return ISO8601DateFormatter().string(from: Date()).prefix(10).description
    }

    let isoFrac = ISO8601DateFormatter()
    isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]

    let fallback = DateFormatter()
    fallback.locale = Locale(identifier: "en_US_POSIX")
    fallback.dateFormat = "yyyy-MM-dd"

    let fallback2 = DateFormatter()
    fallback2.locale = Locale(identifier: "en_US_POSIX")
    fallback2.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

    let date = isoFrac.date(from: value) ?? iso.date(from: value) ?? fallback.date(from: value) ?? fallback2.date(from: value)
    guard let date else { return String(value.prefix(10)) }

    let out = DateFormatter()
    out.locale = Locale(identifier: "en_US_POSIX")
    out.dateFormat = "yyyy-MM-dd"
    return out.string(from: date)
}

func taskStatusDotColor(task: ApiTask) -> Color? {
    guard task.isInProgress else { return nil }
    return (task.has_update_today ?? false) ? .green : .red
}

func orderedStatusRank(_ status: String?) -> Int {
    switch normalize(status) {
    case "in progress": return 0
    case "pending": return 1
    case "on hold": return 2
    case "completed": return 3
    default: return 999
    }
}

// MARK: - ViewModel

final class TaskListViewModel: ObservableObject {
    @Published var tasks: [ApiTask] = []
    @Published var assignedProps: [AssignedProperty] = []
    @Published var assignedCount: Int = 0

    @Published var isLoading = true
    @Published var isLoadingMore = false
    @Published var refreshing = false

    @Published var searchInput = ""
    @Published var searchQuery = ""

    @Published var selectedStatus: TaskStatus = .all
    @Published var selectedProperty: String = "All"

    @Published var online = true

    @Published var activeUpdateKey: String?
    @Published var updateText = ""
    @Published var sendingUpdateKey: String?

    @Published var errorMessage: String?

    private var page = 1
    private let pageSize = 200
    private var totalCount: Int?
    private var hasMore = true
    private var debounceTask: Task<Void, Never>?
    private var monitor: NWPathMonitor?

    func startNetworkMonitoring(embedded: Bool, onlineOverride: Bool?) {
        if embedded, let onlineOverride {
            online = onlineOverride
            return
        }

        guard monitor == nil else { return }

        let monitor = NWPathMonitor()
        self.monitor = monitor

        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.online = (path.status == .satisfied)
            }
        }

        monitor.start(queue: DispatchQueue(label: "TaskListMonitor"))
    }

    deinit {
        debounceTask?.cancel()
        monitor?.cancel()
    }

    func cacheKey(employeeCode: String) -> String {
        "cached_tasks_\(employeeCode.isEmpty ? "anon" : employeeCode)"
    }

    func loadFromCache(employeeCode: String) {
        let key = cacheKey(employeeCode: employeeCode)
        guard let data = UserDefaults.standard.data(forKey: key) else {
            tasks = []
            assignedProps = []
            assignedCount = 0
            totalCount = 0
            hasMore = false
            return
        }

        do {
            let payload = try JSONDecoder().decode(CachedTasksPayload.self, from: data)
            tasks = payload.tasks
            assignedProps = payload.assignedProps
            assignedCount = payload.assignedCount
            totalCount = payload.tasks.count
            hasMore = false
        } catch {
            UserDefaults.standard.removeObject(forKey: key)
            tasks = []
            assignedProps = []
            assignedCount = 0
            totalCount = 0
            hasMore = false
        }
    }

    func saveToCache(employeeCode: String) {
        let key = cacheKey(employeeCode: employeeCode)
        let payload = CachedTasksPayload(
            tasks: tasks,
            assignedProps: assignedProps,
            assignedCount: assignedCount,
            lastSyncedAt: Date().timeIntervalSince1970
        )
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func debouncedSearch(employeeCode: String, embedded: Bool, active: Bool) {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.searchQuery = self.searchInput.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            await refreshAll(employeeCode: employeeCode, embedded: embedded, active: active, forceFullLoader: false)
        }
    }

    @MainActor
    func refreshAll(employeeCode: String, embedded: Bool, active: Bool, forceFullLoader: Bool = true) async {
        guard !(embedded && !active) else { return }

        page = 1
        totalCount = nil
        hasMore = true
        await fetchData(employeeCode: employeeCode, pageToLoad: 1, append: false, showFullLoader: forceFullLoader)
    }

    @MainActor
    func fetchData(employeeCode: String, pageToLoad: Int, append: Bool, showFullLoader: Bool) async {
        guard !employeeCode.isEmpty else {
            tasks = []
            assignedProps = []
            assignedCount = 0
            totalCount = 0
            hasMore = false
            isLoading = false
            isLoadingMore = false
            refreshing = false
            return
        }

        if !online {
            if pageToLoad == 1 && !append {
                if showFullLoader { isLoading = true }
                loadFromCache(employeeCode: employeeCode)
                isLoading = false
                refreshing = false
                isLoadingMore = false
            }
            return
        }

        if append {
            guard hasMore else { return }
            isLoadingMore = true
        } else if showFullLoader {
            isLoading = true
        }

        errorMessage = nil

        do {
            let env = try await TaskService.fetch(
                employeeCode: employeeCode,
                page: pageToLoad,
                pageSize: pageSize,
                search: searchQuery
            )

            let incomingTasks = env.tasks ?? []
            let incomingProps = env.assigned_properties ?? []
            let incomingAssignedCount = env.assigned_properties_count ?? incomingProps.count
            let incomingTotal = env.count ?? incomingTasks.count

            if append {
                let merged = tasks + incomingTasks
                var seen = Set<String>()
                tasks = merged.filter {
                    if seen.contains($0.id) { return false }
                    seen.insert($0.id)
                    return true
                }
            } else {
                tasks = incomingTasks
            }

            assignedProps = incomingProps
            assignedCount = incomingAssignedCount
            totalCount = incomingTotal
            hasMore = pageToLoad * pageSize < incomingTotal
            page = pageToLoad

            saveToCache(employeeCode: employeeCode)
        } catch {
            errorMessage = error.localizedDescription
            loadFromCache(employeeCode: employeeCode)
        }

        isLoading = false
        isLoadingMore = false
        refreshing = false
    }

    @MainActor
    func handleLoadMore(employeeCode: String, embedded: Bool, active: Bool) async {
        guard !(embedded && !active) else { return }
        guard online else { return }
        guard !isLoading, !isLoadingMore, hasMore else { return }

        await fetchData(employeeCode: employeeCode, pageToLoad: page + 1, append: true, showFullLoader: false)
    }

    func taskKey(_ task: ApiTask) -> String {
        "\(task.schedule_id ?? -1)-\(task.task_id ?? -1)-\(task.property_id ?? "")"
    }

    @MainActor
    func sendQuickUpdate(task: ApiTask, employee: EmbeddedEmployeeSwift, onTasksChanged: (() -> Void)?) async {
        let key = taskKey(task)
        let note = updateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return }

        sendingUpdateKey = key
        defer { sendingUpdateKey = nil }

        do {
            try await TaskService.sendTaskUpdate(task: task, updateText: note, employee: employee)

            tasks = tasks.map {
                if $0.id == task.id {
                    return ApiTask(
                        project_id: $0.project_id,
                        project_name: $0.project_name,
                        property_id: $0.property_id,
                        property_name: $0.property_name,
                        schedule_id: $0.schedule_id,
                        schedule_phase_name: $0.schedule_phase_name,
                        schedule_start: $0.schedule_start,
                        schedule_end: $0.schedule_end,
                        schedule_status: $0.schedule_status,
                        schedule_remarks: $0.schedule_remarks,
                        task_id: $0.task_id,
                        task_name: $0.task_name,
                        task_end_date: $0.task_end_date,
                        has_update_today: true
                    )
                }
                return $0
            }

            activeUpdateKey = nil
            updateText = ""
            onTasksChanged?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var projectOptions: [String] {
        let all = assignedProps.compactMap { $0.property_project_label?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ["All"] + all.filter { !$0.isEmpty }
    }

    func propertyLabel(for task: ApiTask) -> String {
        assignedProps.first(where: { $0.property_id == task.property_id })?.property_project_label
        ?? task.projectPropertyLabel
    }

    var finalFilteredData: [ApiTask] {
        tasks
            .filter { task in
                let matchesStatus = selectedStatus == .all || task.normalizedStatus.normalizedKey == selectedStatus.normalizedKey

                let matchesProperty: Bool = {
                    if selectedProperty == "All" { return true }
                    let label = propertyLabel(for: task)
                    return label == selectedProperty
                }()

                let q = online ? searchQuery : searchInput
                let needle = q.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let matchesSearch: Bool = {
                    if needle.isEmpty { return true }
                    let haystacks = [
                        task.schedule_phase_name,
                        task.task_name,
                        task.property_id,
                        task.property_name,
                        task.project_name
                    ]
                    .compactMap { $0?.lowercased() }

                    return haystacks.contains { $0.contains(needle) }
                }()

                return matchesStatus && matchesProperty && matchesSearch
            }
            .sorted {
                let r1 = orderedStatusRank($0.schedule_status)
                let r2 = orderedStatusRank($1.schedule_status)
                if r1 != r2 { return r1 < r2 }
                return $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending
            }
    }
}

// MARK: - Card

struct TaskCardView: View {
    let task: ApiTask
    let propertyLabel: String
    let activeUpdateKey: String?
    let updateText: String
    let sending: Bool
    let onToggleQuickUpdate: () -> Void
    let onTextChange: (String) -> Void
    let onSend: () -> Void
    let onTapMain: () -> Void

    private var cardKey: String {
        "\(task.schedule_id ?? -1)-\(task.task_id ?? -1)-\(task.property_id ?? "")"
    }

    var body: some View {
        let showQuickUpdate = task.isInProgress && !(task.has_update_today ?? false)
        let dotColor = taskStatusDotColor(task: task)

        VStack(alignment: .leading, spacing: 0) {
            Button(action: onTapMain) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Text(task.displayTitle)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 6) {
                            StatusPill(
                                status: task.normalizedStatus,
                                showDot: task.isInProgress,
                                dotColor: dotColor
                            )

                            if showQuickUpdate {
                                Button(action: onToggleQuickUpdate) {
                                    Image(systemName: "chat.bubble")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Color(red: 153/255, green: 27/255, blue: 27/255))
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(propertyLabel)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
            }
            .buttonStyle(.plain)

            if showQuickUpdate && activeUpdateKey == cardKey {
                VStack(alignment: .leading, spacing: 10) {
                    TextEditor(text: Binding(
                        get: { updateText },
                        set: { onTextChange($0) }
                    ))
                    .frame(minHeight: 64, maxHeight: 120)
                    .padding(8)
                    .background(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.black.opacity(0.10), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    HStack {
                        Spacer()

                        Button(action: onSend) {
                            HStack(spacing: 8) {
                                if sending {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "paperplane.fill")
                                }
                                Text("Send")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background((updateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending) ? Color.gray : Color.blue)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(updateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                    }
                }
                .padding(10)
                .background(Color(red: 249/255, green: 250/255, blue: 251/255))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.black.opacity(0.08), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.black.opacity(0.08), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 3)
    }
}

// MARK: - Main screen

struct TaskListView: View {
    let embedded: Bool
    let employee: EmbeddedEmployeeSwift?
    let active: Bool
    let onlineOverride: Bool?
    let refreshKey: Int
    let onTasksChanged: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = TaskListViewModel()
    @State private var selectedTask: ApiTask?

    init(
        embedded: Bool = false,
        employee: EmbeddedEmployeeSwift? = nil,
        active: Bool = true,
        onlineOverride: Bool? = nil,
        refreshKey: Int = 0,
        onTasksChanged: (() -> Void)? = nil
    ) {
        self.embedded = embedded
        self.employee = employee
        self.active = active
        self.onlineOverride = onlineOverride
        self.refreshKey = refreshKey
        self.onTasksChanged = onTasksChanged
    }

    private var employeeCode: String { employee?.employee_code ?? "" }
    private var firstName: String { employee?.first_name ?? "" }
    private var lastName: String { employee?.last_name ?? "" }

    private var displaySubheader: String {
        let propertyCount = (vm.assignedCount == 0) ? vm.assignedProps.count : vm.assignedCount
        let taskCount = vm.finalFilteredData.count
        let text: String = "\(propertyCount) properties • \(taskCount) tasks"
        return text
    }

    var body: some View {
        let isEmbedded = embedded
        let isOnline = vm.online

        return VStack(spacing: 0) {
            if !isEmbedded {
                header
            } else if !isOnline {
                offlineBanner
            }

            searchAndFilters

            if vm.isLoading && vm.tasks.isEmpty {
                loadingView
            } else if let error = vm.errorMessage, vm.tasks.isEmpty {
                errorView(error)
            } else {
                taskList
            }
        }
        .background(Color.pageBG.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .task {
            vm.startNetworkMonitoring(embedded: embedded, onlineOverride: onlineOverride)
            await vm.refreshAll(employeeCode: employeeCode, embedded: embedded, active: active)
        }
        .onChange(of: refreshKey) { _, _ in
            Task {
                await vm.refreshAll(employeeCode: employeeCode, embedded: embedded, active: active)
            }
        }
        .onChange(of: vm.searchInput) { _, _ in
            vm.debouncedSearch(employeeCode: employeeCode, embedded: embedded, active: active)
        }
        .navigationDestination(item: $selectedTask) { task in
            destinationView(for: task)
        }
    }

    // Extracted to help the type checker
    @ViewBuilder
    private func destinationView(for task: ApiTask) -> some View {
        let scheduleObj = Schedule(
            scheduleid: task.schedule_id ?? -1,
            phasename: task.schedule_phase_name ?? "",
            status: task.schedule_status ?? "",
            remarks: task.schedule_remarks ?? "",
            startdate: toYMD(task.schedule_start),
            enddate: toYMD(task.schedule_end),
            property_id: task.property_id,
            task_id: task.task_id.map(String.init)
        )

        let scheduleJSON: String = {
            if let data = try? JSONEncoder().encode(scheduleObj),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return ""
        }()

        TaskManagementFormView(
            params: TaskManagementFormRouteParams(
                propertyId: task.property_id ?? "",
                schedule_id: String(task.schedule_id ?? -1),
                schedule: scheduleJSON,
                fromNotification: "0",
                first_name: firstName.isEmpty ? nil : firstName,
                last_name: lastName.isEmpty ? nil : lastName,
                email: nil,
                job_title: nil,
                employee_code: employeeCode.isEmpty ? nil : employeeCode,
                phone_number: nil,
                projectId: task.project_id,
                propertyName: task.property_name,
                projectLocation: nil
            )
        )
    }

    private var header: some View {
        VStack(spacing: 0) {
            if !vm.online {
                offlineBanner
            }

            HStack {
                HeaderIconButton(systemName: "arrow.left") {
                    dismiss()
                }

                Spacer()

                VStack(spacing: 2) {
                    Text("Task List")
                        .font(.system(size: 16, weight: .black))
                        .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))

                    Text(displaySubheader)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                }

                Spacer()

                HeaderIconButton(systemName: "house.fill") {
                    dismiss()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(Color.white)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.black.opacity(0.08))
                    .frame(height: 1)
            }
        }
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "icloud.slash")
                .foregroundStyle(Color(red: 122/255, green: 91/255, blue: 0))
            Text("You’re offline")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(red: 122/255, green: 91/255, blue: 0))
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(red: 1.0, green: 0.956, blue: 0.8))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)
        }
    }

    private var searchAndFilters: some View {
        HStack(spacing: 10) {
            SearchField(text: $vm.searchInput, placeholder: "Search phase / task / property")

            Menu {
                Button("All Properties") {
                    vm.selectedProperty = "All"
                }
                ForEach(vm.projectOptions.filter { $0 != "All" }, id: \.self) { label in
                    Button(label) {
                        vm.selectedProperty = label
                    }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title3)
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
            }

            Menu {
                ForEach(TaskStatus.presetFilters, id: \.label) { status in
                    Button(status.label) {
                        vm.selectedStatus = status
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title3)
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            Spacer()
            ProgressView().tint(.blue)
            Text(vm.online ? "Loading tasks..." : "Loading offline cache...")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.blue)
            Spacer()
        }
    }

    private func errorView(_ error: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Text("Failed to load")
                .font(.headline)
            Text(error)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Retry") {
                Task {
                    await vm.refreshAll(employeeCode: employeeCode, embedded: embedded, active: active)
                }
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding()
    }

    private var taskList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(vm.finalFilteredData) { task in
                    TaskCardView(
                        task: task,
                        propertyLabel: vm.propertyLabel(for: task),
                        activeUpdateKey: vm.activeUpdateKey,
                        updateText: vm.updateText,
                        sending: vm.sendingUpdateKey == vm.taskKey(task),
                        onToggleQuickUpdate: {
                            let key = vm.taskKey(task)
                            if vm.activeUpdateKey == key {
                                vm.activeUpdateKey = nil
                                vm.updateText = ""
                            } else {
                                vm.activeUpdateKey = key
                                vm.updateText = ""
                            }
                        },
                        onTextChange: { vm.updateText = $0 },
                        onSend: {
                            Task {
                                await vm.sendQuickUpdate(
                                    task: task,
                                    employee: employee ?? EmbeddedEmployeeSwift(
                                        first_name: nil,
                                        last_name: nil,
                                        employee_code: nil,
                                        email: nil,
                                        job_title: nil,
                                        phone_number: nil
                                    ),
                                    onTasksChanged: onTasksChanged
                                )
                            }
                        },
                        onTapMain: {
                            selectedTask = task
                        }
                    )
                    .onAppear {
                        if task.id == vm.finalFilteredData.last?.id {
                            Task {
                                await vm.handleLoadMore(employeeCode: employeeCode, embedded: embedded, active: active)
                            }
                        }
                    }
                }

                if vm.isLoadingMore {
                    VStack(spacing: 6) {
                        ProgressView().tint(.blue)
                        Text("Loading more tasks…")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                    }
                    .padding(.vertical, 16)
                }

                if vm.finalFilteredData.isEmpty && !vm.isLoading {
                    Text(vm.online ? "No tasks match your filters." : "No cached tasks found.")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
                        .padding(.vertical, 24)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
            .padding(.top, 2)
        }
        .refreshable {
            vm.refreshing = true
            await vm.refreshAll(employeeCode: employeeCode, embedded: embedded, active: active)
        }
    }
}

// MARK: - Embedded wrapper

struct TaskListEmbeddedView: View {
    let employee: EmbeddedEmployeeSwift
    let active: Bool
    let online: Bool
    let refreshKey: Int
    let onTasksChanged: (() -> Void)?

    var body: some View {
        TaskListView(
            embedded: true,
            employee: employee,
            active: active,
            onlineOverride: online,
            refreshKey: refreshKey,
            onTasksChanged: onTasksChanged
        )
    }
}
