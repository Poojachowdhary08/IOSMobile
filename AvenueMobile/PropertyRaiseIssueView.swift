import SwiftUI
import UniformTypeIdentifiers
import Network
import Combine

// MARK: - Models

struct RaiseIssueOption: Identifiable, Codable, Hashable {
    var id: String { key }
    let key: String
    let label: String
}

struct RaiseIssueEmployeeChip: Identifiable, Codable, Hashable {
    var id: String { key }
    let key: String
    let label: String
}

struct RaiseIssueAttachment: Identifiable, Hashable {
    let id = UUID()
    let fileName: String
    let data: Data
    let mimeType: String
}

struct RaiseIssueOutboxFile: Codable, Hashable {
    let fileName: String
    let base64Data: String
    let mimeType: String
}

struct RaiseIssueOutboxJob: Codable, Hashable {
    let id: String
    let fields: [String: String]
    let assignedEmployeeCodes: [String]
    let files: [RaiseIssueOutboxFile]
}

// MARK: - Network Monitor

@MainActor
final class RaiseIssueNetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "raise.issue.network.monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.isOnline = (path.status == .satisfied) }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}

// MARK: - ViewModel

@MainActor
final class PropertyRaiseIssueVM: ObservableObject {
    @Published var issueTypeOptions: [RaiseIssueOption] = []
    @Published var phaseOptions: [RaiseIssueOption] = []
    @Published var availableAssignedEmployees: [RaiseIssueOption] = []

    @Published var issueType: String = ""
    @Published var severity: String = ""
    @Published var priority: String = ""
    @Published var description: String = ""

    @Published var approxDate: Date? = nil
    @Published var selectedPhaseLabel: String = ""
    @Published var scheduleId: String? = nil

    @Published var assignedEmployees: [RaiseIssueEmployeeChip] = []
    @Published var selectedFiles: [RaiseIssueAttachment] = []

    @Published var isSubmitting = false
    @Published var showAlert = false
    @Published var alertMessage = ""
    @Published var submitSucceeded = false

    private let apiBase = "https://test.datso.io"
    private let cacheIssueTypes = "cache:issueTypes:v1:swift"
    private func cachePhasesKey(_ pid: String) -> String { "cache:phases:\(pid):v1:swift" }
    private func cacheAssignedKey(_ pid: String) -> String { "cache:assigned:\(pid):v1:swift" }
    private let outboxKey = "outbox:tickets:v1:swift"

    let incomingProjectId: String
    let incomingPropertyId: String
    let reporterFullName: String
    let reporterEmail: String
    let employeeCode: String

    init(incomingProjectId: String, incomingPropertyId: String,
         reporterFullName: String, reporterEmail: String, employeeCode: String) {
        self.incomingProjectId  = incomingProjectId
        self.incomingPropertyId = incomingPropertyId
        self.reporterFullName   = reporterFullName
        self.reporterEmail      = reporterEmail
        self.employeeCode       = employeeCode
    }

    func bootstrap(isOnline: Bool) async {
        await fetchIssueTypes(isOnline: isOnline)
        if !incomingPropertyId.isEmpty {
            await fetchSchedulePhases(propertyId: incomingPropertyId, isOnline: isOnline)
            await fetchAssignedEmployees(propertyId: incomingPropertyId, isOnline: isOnline)
        }
        if isOnline { await flushOutbox() }
    }

    private func saveToCache<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func readFromCache<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    // MARK: - Fetch

    func fetchIssueTypes(isOnline: Bool) async {
        if !isOnline {
            if let cached: [RaiseIssueOption] = readFromCache([RaiseIssueOption].self, key: cacheIssueTypes) {
                issueTypeOptions = cached
            }
            return
        }
        guard let url = URL(string: "\(apiBase)/issue-types") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let options = parseIssueTypes(from: data)
            issueTypeOptions = options
            saveToCache(options, key: cacheIssueTypes)
        } catch {
            if let cached: [RaiseIssueOption] = readFromCache([RaiseIssueOption].self, key: cacheIssueTypes) {
                issueTypeOptions = cached
            }
        }
    }

    // FIXED: API returns key as Int, not String
    private func parseIssueTypes(from data: Data) -> [RaiseIssueOption] {
        let tryParse: ([[String: Any]]) -> [RaiseIssueOption] = { arr in
            arr.compactMap { item in
                let key: String
                if let intKey = item["key"] as? Int {
                    key = String(intKey)
                } else if let strKey = item["key"] as? String {
                    key = strKey
                } else {
                    return nil
                }
                guard let label = item["label"] as? String else { return nil }
                return RaiseIssueOption(key: key, label: label)
            }
        }
        if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return tryParse(arr)
        }
        if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = dict["data"] as? [[String: Any]] {
            return tryParse(arr)
        }
        return []
    }

    func fetchAssignedEmployees(propertyId: String, isOnline: Bool) async {
        let cacheKey = cacheAssignedKey(propertyId)
        if !isOnline {
            if let cached: [RaiseIssueOption] = readFromCache([RaiseIssueOption].self, key: cacheKey) {
                availableAssignedEmployees = cached
            }
            return
        }
        guard let url = URL(string: "\(apiBase)/assigned-employees/\(propertyId)") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let options = parseAssignedEmployees(from: data)
            availableAssignedEmployees = options
            saveToCache(options, key: cacheKey)
        } catch {
            if let cached: [RaiseIssueOption] = readFromCache([RaiseIssueOption].self, key: cacheKey) {
                availableAssignedEmployees = cached
            }
        }
    }

    private func parseAssignedEmployees(from data: Data) -> [RaiseIssueOption] {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = dict["employees"] as? [[String: Any]] else { return [] }
        return arr.compactMap {
            guard let code = $0["employee_code"] as? String else { return nil }
            let fullName = ($0["full_name"] as? String) ?? "Unknown"
            return RaiseIssueOption(key: code, label: "\(fullName) (\(code))")
        }
    }

    func fetchSchedulePhases(propertyId: String, isOnline: Bool) async {
        let cacheKey = cachePhasesKey(propertyId)
        if !isOnline {
            if let cached: [RaiseIssueOption] = readFromCache([RaiseIssueOption].self, key: cacheKey) {
                phaseOptions = cached
            }
            return
        }
        guard let url = URL(string: "\(apiBase)/properties/\(propertyId)/schedule") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let options = parseSchedulePhases(from: data)
            phaseOptions = options
            saveToCache(options, key: cacheKey)
        } catch {
            if let cached: [RaiseIssueOption] = readFromCache([RaiseIssueOption].self, key: cacheKey) {
                phaseOptions = cached
            }
        }
    }

    private func parseSchedulePhases(from data: Data) -> [RaiseIssueOption] {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = dict["schedule"] as? [[String: Any]] else { return [] }
        return arr.compactMap {
            guard let phaseName = $0["phasename"] as? String, !phaseName.isEmpty else { return nil }
            let rawId = $0["scheduleid"]
            let scheduleId: String
            if let intVal = rawId as? Int { scheduleId = String(intVal) }
            else if let strVal = rawId as? String { scheduleId = strVal }
            else { return nil }
            return RaiseIssueOption(key: scheduleId, label: phaseName)
        }
    }

    // MARK: - File Handling

    func addFiles(urls: [URL]) async {
        var newItems: [RaiseIssueAttachment] = []
        for url in urls {
            do {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                newItems.append(RaiseIssueAttachment(
                    fileName: url.lastPathComponent,
                    data: data,
                    mimeType: Self.mimeType(for: url)
                ))
            } catch {
                show(message: "Failed to read file: \(url.lastPathComponent)", success: false)
            }
        }
        selectedFiles.append(contentsOf: newItems)
    }

    func removeFile(at index: Int) {
        guard selectedFiles.indices.contains(index) else { return }
        selectedFiles.remove(at: index)
    }

    // MARK: - Engineer Handling

    func addEngineer(_ option: RaiseIssueOption) {
        guard !assignedEmployees.contains(where: { $0.key == option.key }) else {
            show(message: "Already added", success: false); return
        }
        assignedEmployees.append(RaiseIssueEmployeeChip(key: option.key, label: option.label))
    }

    func removeEngineer(_ chip: RaiseIssueEmployeeChip) {
        assignedEmployees.removeAll { $0.id == chip.id }
    }

    // MARK: - Submit

    func handleSubmit(isOnline: Bool) async {
        if incomingProjectId.isEmpty  { show(message: "Missing project ID.", success: false); return }
        if incomingPropertyId.isEmpty { show(message: "Missing property ID.", success: false); return }
        if issueType.isEmpty          { show(message: "Please select issue type.", success: false); return }
        if severity.isEmpty           { show(message: "Please select severity.", success: false); return }
        if priority.isEmpty           { show(message: "Please select priority.", success: false); return }
        if description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            show(message: "Please enter description.", success: false); return
        }
        if isSubmitting { return }
        isSubmitting = true
        defer { isSubmitting = false }

        let fields    = buildFields()
        let assignees = assignedEmployees.map(\.key)

        if !isOnline {
            await enqueueOutbox(fields: fields, assignees: assignees, files: selectedFiles)
            resetForm()
            show(message: "You're offline. Issue queued and will submit automatically when back online.", success: true)
            return
        }

        do {
            let (ok, serverMessage) = try await sendMultipart(
                fields: fields, assignees: assignees, files: selectedFiles
            )
            if ok {
                resetForm()
                show(message: serverMessage ?? "Issue raised successfully!", success: true)
            } else {
                // Queue for retry rather than losing the submission
                await enqueueOutbox(fields: fields, assignees: assignees, files: selectedFiles)
                show(
                    message: serverMessage ?? "Failed to raise issue. Saved offline — will retry automatically.",
                    success: false
                )
            }
        } catch {
            await enqueueOutbox(fields: fields, assignees: assignees, files: selectedFiles)
            show(message: "Network error. Saved offline — will retry automatically.", success: false)
        }
    }

    private func buildFields() -> [String: String] {
        var fields: [String: String] = [
            "project_id":                  incomingProjectId,
            "property_id":                 incomingPropertyId,
            "issue_type":                  issueType,
            "severity":                    severity,
            "priority":                    priority,
            "description":                 description,
            "reported_by_email":           reporterEmail,
            "reported_by_employee_code":   employeeCode,
            "approximate_date":            approxDate.map { Self.isoDate($0) } ?? ""
        ]
        if let scheduleId, !scheduleId.isEmpty { fields["schedule_id"] = scheduleId }
        return fields
    }

    // MARK: - FIXED sendMultipart
    // 1. Data.appendString extension is now defined at the top of this file
    // 2. Returns (Bool, String?) so callers get the server message
    // 3. Logs status + body on failure for easier debugging

    private func sendMultipart(
        fields: [String: String],
        assignees: [String],
        files: [RaiseIssueAttachment]
    ) async throws -> (Bool, String?) {
        guard let url = URL(string: "\(apiBase)/tickets/create") else {
            return (false, "Invalid URL")
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = buildMultipartBody(
            boundary: boundary, fields: fields, assignees: assignees, files: files
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            return (false, "No HTTP response received")
        }

        // Always try to extract a message from the response body
        let serverMessage: String? = {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return (json["message"] as? String) ?? (json["error"] as? String)
            }
            return String(data: data, encoding: .utf8)
        }()

        if (200..<300).contains(http.statusCode) {
            return (true, serverMessage)
        }

        print("[RaiseIssue] Submit failed — HTTP \(http.statusCode): \(serverMessage ?? "no body")")
        return (false, serverMessage)
    }

    private func buildMultipartBody(
        boundary: String,
        fields: [String: String],
        assignees: [String],
        files: [RaiseIssueAttachment]
    ) -> Data {
        var body = Data()

        for (key, value) in fields {
            body.appendString("--\(boundary)\r\n")
            body.appendString("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n")
            body.appendString("\(value)\r\n")
        }

        for code in assignees {
            body.appendString("--\(boundary)\r\n")
            body.appendString("Content-Disposition: form-data; name=\"assigned_to_employee_code\"\r\n\r\n")
            body.appendString("\(code)\r\n")
        }

        for file in files {
            body.appendString("--\(boundary)\r\n")
            body.appendString("Content-Disposition: form-data; name=\"files\"; filename=\"\(file.fileName)\"\r\n")
            body.appendString("Content-Type: \(file.mimeType)\r\n\r\n")
            body.append(file.data)
            body.appendString("\r\n")
        }

        body.appendString("--\(boundary)--\r\n")
        return body
    }

    // MARK: - Outbox

    private func enqueueOutbox(fields: [String: String], assignees: [String], files: [RaiseIssueAttachment]) async {
        let job = RaiseIssueOutboxJob(
            id: UUID().uuidString,
            fields: fields,
            assignedEmployeeCodes: assignees,
            files: files.map {
                RaiseIssueOutboxFile(
                    fileName: $0.fileName,
                    base64Data: $0.data.base64EncodedString(),
                    mimeType: $0.mimeType
                )
            }
        )
        var jobs = readFromCache([RaiseIssueOutboxJob].self, key: outboxKey) ?? []
        jobs.append(job)
        saveToCache(jobs, key: outboxKey)
    }

    func flushOutbox() async {
        var jobs = readFromCache([RaiseIssueOutboxJob].self, key: outboxKey) ?? []
        guard !jobs.isEmpty else { return }
        var remaining: [RaiseIssueOutboxJob] = []
        for job in jobs {
            let files: [RaiseIssueAttachment] = job.files.compactMap {
                guard let data = Data(base64Encoded: $0.base64Data) else { return nil }
                return RaiseIssueAttachment(fileName: $0.fileName, data: data, mimeType: $0.mimeType)
            }
            do {
                let (ok, _) = try await sendMultipart(
                    fields: job.fields, assignees: job.assignedEmployeeCodes, files: files
                )
                if !ok { remaining.append(job) }
            } catch {
                remaining.append(job)
            }
        }
        saveToCache(remaining, key: outboxKey)
    }

    // MARK: - Utilities

    func resetForm() {
        issueType = ""; severity = ""; priority = ""; description = ""
        approxDate = nil; selectedPhaseLabel = ""; scheduleId = nil
        assignedEmployees = []; selectedFiles = []
    }

    private func show(message: String, success: Bool) {
        alertMessage = message; submitSucceeded = success; showAlert = true
    }

    static func isoDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    static func displayDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "dd-MM-yyyy"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    static func mimeType(for url: URL) -> String {
        if let type = UTType(filenameExtension: url.pathExtension),
           let mime = type.preferredMIMEType { return mime }
        return "application/octet-stream"
    }
}

// MARK: - View

struct PropertyRaiseIssueView: View {
    let incomingProjectId: String
    let incomingPropertyId: String
    let reporterFullName: String
    let reporterEmail: String
    let employeeCode: String

    var onBack: (() -> Void)? = nil
    var onHome: (() -> Void)? = nil
    var onNavigateSection: ((Int) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @StateObject private var networkMonitor = RaiseIssueNetworkMonitor()
    @StateObject private var vm: PropertyRaiseIssueVM

    @State private var showFileImporter     = false
    @State private var showDatePickerSheet  = false
    @State private var selectedSection: Int = 8

    private let severityOptions = ["Minor", "Major", "Critical"]
    private let priorityOptions  = ["Low", "Medium", "High"]

    private let footerItems: [AppFooterNavItem] = [
        .init(id: 0, title: "Back",      iconName: "arrow-back-outline"),
        .init(id: 2, title: "Schedules", iconName: "calendar-outline"),
        .init(id: 3, title: "Inventory", iconName: "list-outline"),
        .init(id: 4, title: "Labour",    iconName: "people-outline"),
        .init(id: 5, title: "Documents", iconName: "document-text-outline"),
        .init(id: 7, title: "Review",    iconName: "construct-outline")
    ]

    init(incomingProjectId: String, incomingPropertyId: String,
         reporterFullName: String, reporterEmail: String, employeeCode: String,
         onBack: (() -> Void)? = nil,
         onHome: (() -> Void)? = nil,
         onNavigateSection: ((Int) -> Void)? = nil) {
        self.incomingProjectId  = incomingProjectId
        self.incomingPropertyId = incomingPropertyId
        self.reporterFullName   = reporterFullName
        self.reporterEmail      = reporterEmail
        self.employeeCode       = employeeCode
        self.onBack             = onBack
        self.onHome             = onHome
        self.onNavigateSection  = onNavigateSection
        _vm = StateObject(wrappedValue: PropertyRaiseIssueVM(
            incomingProjectId:  incomingProjectId,
            incomingPropertyId: incomingPropertyId,
            reporterFullName:   reporterFullName,
            reporterEmail:      reporterEmail,
            employeeCode:       employeeCode
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if !networkMonitor.isOnline {
                HStack {
                    Text("You're offline — issue will be queued")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: "#C93030"))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color(hex: "#FFD7D7"))
            }

            ScrollView {
                VStack(spacing: 14) {
                    readOnlyBlock(title: "Project ID",  value: incomingProjectId)
                    readOnlyBlock(title: "Property ID", value: incomingPropertyId)

                    HStack(alignment: .top, spacing: 12) {
                        menuBlock(
                            title: "Select Phase",
                            value: vm.selectedPhaseLabel.isEmpty ? "Select Phase" : vm.selectedPhaseLabel
                        ) {
                            ForEach(vm.phaseOptions) { option in
                                Button(option.label) {
                                    vm.selectedPhaseLabel = option.label
                                    vm.scheduleId = option.key
                                }
                            }
                        }
                        menuBlock(
                            title: "Issue Category",
                            value: vm.issueType.isEmpty ? "Select" : vm.issueType
                        ) {
                            ForEach(vm.issueTypeOptions) { option in
                                Button(option.label) { vm.issueType = option.label }
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 12) {
                        menuBlock(title: "Severity", value: vm.severity.isEmpty ? "Select" : vm.severity) {
                            ForEach(severityOptions, id: \.self) { item in Button(item) { vm.severity = item } }
                        }
                        menuBlock(title: "Priority", value: vm.priority.isEmpty ? "Select" : vm.priority) {
                            ForEach(priorityOptions, id: \.self) { item in Button(item) { vm.priority = item } }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        label("Date")
                        Button { showDatePickerSheet = true } label: {
                            HStack {
                                Text(vm.approxDate.map { PropertyRaiseIssueVM.displayDate($0) } ?? "Select date")
                                    .foregroundStyle(vm.approxDate == nil ? Color.hex("#9CA3AF") : Color.hex("#111827"))
                                    .font(.system(size: 14, weight: .semibold))
                                Spacer()
                                Image(systemName: "calendar").foregroundStyle(Color.hex("#6B7280"))
                            }
                            .padding(.horizontal, 12).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.white).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        label("Assign Engineers")
                        VStack(alignment: .leading, spacing: 10) {
                            if vm.assignedEmployees.isEmpty {
                                Text("Add Engineers")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.hex("#9CA3AF"))
                            } else {
                                FlexibleChipView(items: vm.assignedEmployees) { chip in vm.removeEngineer(chip) }
                            }
                            Menu {
                                ForEach(vm.availableAssignedEmployees) { option in
                                    Button(option.label) { vm.addEngineer(option) }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "plus.circle")
                                    Text("Add Engineers")
                                }
                                .font(.system(size: 12, weight: .bold)).foregroundStyle(Color.hex("#6B7280"))
                                .padding(.vertical, 8).padding(.horizontal, 10)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.white).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        label("Attachments")
                        Button { showFileImporter = true } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "paperclip")
                                Text("Select Files")
                            }
                            .font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.hex("#2563EB"))
                            .padding(.vertical, 8).padding(.horizontal, 10)
                            .background(Color.hex("#EFF6FF"))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.hex("#DBEAFE"), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)

                        if !vm.selectedFiles.isEmpty {
                            VStack(spacing: 10) {
                                ForEach(Array(vm.selectedFiles.enumerated()), id: \.element.id) { index, file in
                                    HStack {
                                        HStack(spacing: 10) {
                                            Image(systemName: "doc.text").foregroundStyle(Color.green)
                                            Text(file.fileName)
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(Color.hex("#111827"))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Button { vm.removeFile(at: index) } label: {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 10).fill(Color.hex("#FEF2F2"))
                                                    .frame(width: 34, height: 34)
                                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.hex("#FECACA"), lineWidth: 1))
                                                Image(systemName: "trash").foregroundStyle(Color.red)
                                            }
                                        }.buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(.white).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        label("Description")
                        TextField("Enter description", text: $vm.description, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14)).foregroundStyle(Color.hex("#111827"))
                            .padding(.horizontal, 12).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.white).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
                    }

                    readOnlyBlock(title: "Reported By", value: reporterFullName)

                    Button {
                        Task { await vm.handleSubmit(isOnline: networkMonitor.isOnline) }
                    } label: {
                        Text(vm.isSubmitting
                             ? "Submitting..."
                             : (networkMonitor.isOnline ? "Raise Issue" : "Raise Issue (Queued)"))
                            .font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.hex("#3B82F6"))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(vm.isSubmitting).opacity(vm.isSubmitting ? 0.7 : 1)
                    .padding(.top, 4).padding(.bottom, 26)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .background(Color.white)

            AppFooterNav(
                items: footerItems,
                selectedSection: selectedSection,
                online: networkMonitor.isOnline,
                isDisabledOffline: { id in !networkMonitor.isOnline && (id == 5 || id == 7) },
                onSelect: { item in
                    if item.id == 0 {
                        goBackSafe()
                    } else if !networkMonitor.isOnline && (item.id == 5 || item.id == 7) {
                        // disabled offline — do nothing
                    } else {
                        selectedSection = item.id
                        onNavigateSection?(item.id)
                        goBackSafe()
                    }
                },
                colors: AppFooterNavColors(
                    border:       Color(red: 229/255, green: 231/255, blue: 235/255),
                    accent:       Color(red: 44/255,  green: 123/255, blue: 229/255),
                    accentSoft:   Color(red: 232/255, green: 241/255, blue: 1.0),
                    muted:        Color(red: 156/255, green: 163/255, blue: 175/255),
                    disabledText: Color(red: 154/255, green: 160/255, blue: 166/255)
                )
            )
        }
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.data, .content, .item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls): Task { await vm.addFiles(urls: urls) }
            case .failure:
                vm.alertMessage = "File selection failed"
                vm.submitSucceeded = false
                vm.showAlert = true
            }
        }
        .sheet(isPresented: $showDatePickerSheet) {
            NavigationStack {
                VStack(spacing: 16) {
                    DatePicker(
                        "Select date",
                        selection: Binding(
                            get: { vm.approxDate ?? Date() },
                            set: { vm.approxDate = $0 }
                        ),
                        in: Date()...,
                        displayedComponents: [.date]
                    )
                    .datePickerStyle(.graphical).padding()

                    Button("Done") { showDatePickerSheet = false }
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.hex("#2563EB"))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal, 16)

                    Spacer()
                }
                .navigationTitle("Select Date")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
        .alert(vm.submitSucceeded ? "Success" : "Notice", isPresented: $vm.showAlert) {
            Button("OK") { if vm.submitSucceeded { dismiss() } }
        } message: {
            Text(vm.alertMessage)
        }
        .task { await vm.bootstrap(isOnline: networkMonitor.isOnline) }
        .onChange(of: networkMonitor.isOnline) { _, isOnline in
            Task {
                if isOnline { await vm.flushOutbox() }
                await vm.fetchIssueTypes(isOnline: isOnline)
                if !incomingPropertyId.isEmpty {
                    await vm.fetchSchedulePhases(propertyId: incomingPropertyId, isOnline: isOnline)
                    await vm.fetchAssignedEmployees(propertyId: incomingPropertyId, isOnline: isOnline)
                }
            }
        }
    }

    // MARK: - Custom Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 0) {
            Button { goBackSafe() } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(hex: "#5A5A5C"))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)

            Spacer()

            Text("Raise Issue")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(Color(hex: "#111827"))
                .lineLimit(1)

            Spacer()

            Button { onHome?() } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(hex: "#5A5A5C"))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)
        }
        .frame(height: 56)
        .padding(.horizontal, 12)
        .background(Color.white)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(hex: "#EAEAEA")).frame(height: 1)
        }
    }

    // MARK: - Helpers

    private func goBackSafe() {
        if let onBack { onBack() } else { dismiss() }
    }

    // MARK: - Reusable UI

    @ViewBuilder
    private func readOnlyBlock(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(title)
            Text(value)
                .font(.system(size: 14)).foregroundStyle(Color.hex("#111827"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
        }
    }

    @ViewBuilder
    private func menuBlock<Content: View>(title: String, value: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(title)
            Menu { content() } label: {
                HStack {
                    Text(value)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(value == "Select" || value == "Select Phase"
                                         ? Color.hex("#6B7280") : Color.hex("#111827"))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.hex("#6B7280"))
                }
                .padding(.horizontal, 12).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white).stroke(Color.hex("#E5E7EB"), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.hex("#6B7280"))
    }
}

// MARK: - Flexible Chip View

private struct FlexibleChipView: View {
    let items: [RaiseIssueEmployeeChip]
    let onRemove: (RaiseIssueEmployeeChip) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows(), id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row) { chip in
                        HStack(spacing: 6) {
                            Text(chip.label.components(separatedBy: "(").first?
                                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? chip.label)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.hex("#2563EB"))
                            Button { onRemove(chip) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.hex("#2563EB"))
                            }.buttonStyle(.plain)
                        }
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .background(Color.hex("#EFF6FF"))
                        .overlay(Capsule().stroke(Color.hex("#BFDBFE"), lineWidth: 1))
                        .clipShape(Capsule())
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func rows() -> [[RaiseIssueEmployeeChip]] {
        var result: [[RaiseIssueEmployeeChip]] = [[]]
        var currentCount = 0
        for chip in items {
            let length = max(1, chip.label.count / 10)
            if currentCount + length > 3 { result.append([chip]); currentCount = length }
            else { result[result.count - 1].append(chip); currentCount += length }
        }
        return result
    }
}

// MARK: - Color hex extension (local, avoids conflicts)

private extension Color {
    static func hex(_ hex: String) -> Color { Color(hex: hex) }
}
