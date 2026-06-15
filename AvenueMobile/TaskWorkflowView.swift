import SwiftUI
import Combine

// MARK: - Models

struct WorkflowNoteItem: Codable, Identifiable {
    let note_id: String
    let note_text: String
    let created_at: String
    let created_by: String

    var id: String { note_id }
}

struct WorkflowScheduleItem: Codable, Identifiable, Hashable {
    let scheduleid: Int
    let phasename: String
    let status: String
    let startdate: String?
    let enddate: String?
    var x: CGFloat?
    var y: CGFloat?
    let exp_startdate: String?
    let exp_enddate: String?
    let depends_on_scheduleid: [Int]?
    let completion_percentage: Double?
    let synthetic: Bool?
    // FIX: task_id may come as Int or String from the API
    var task_id: String?
    let property_id: String?

    enum CodingKeys: String, CodingKey {
        case scheduleid, phasename, status, startdate, enddate
        case x, y, exp_startdate, exp_enddate
        case depends_on_scheduleid, completion_percentage
        case synthetic = "_synthetic"
        case task_id
        case property_id
    }

    // Custom decode so task_id Int → String works
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scheduleid             = try c.decode(Int.self,    forKey: .scheduleid)
        phasename              = try c.decode(String.self, forKey: .phasename)
        status                 = try c.decode(String.self, forKey: .status)
        startdate              = try? c.decode(String.self, forKey: .startdate)
        enddate                = try? c.decode(String.self, forKey: .enddate)
        x                      = try? c.decode(CGFloat.self, forKey: .x)
        y                      = try? c.decode(CGFloat.self, forKey: .y)
        exp_startdate          = try? c.decode(String.self, forKey: .exp_startdate)
        exp_enddate            = try? c.decode(String.self, forKey: .exp_enddate)
        depends_on_scheduleid  = try? c.decode([Int].self, forKey: .depends_on_scheduleid)
        completion_percentage  = try? c.decode(Double.self, forKey: .completion_percentage)
        synthetic              = try? c.decode(Bool.self,   forKey: .synthetic)
        property_id            = try? c.decode(String.self, forKey: .property_id)
        // task_id can be Int or String
        if let intVal = try? c.decode(Int.self, forKey: .task_id) {
            task_id = String(intVal)
        } else {
            task_id = try? c.decode(String.self, forKey: .task_id)
        }
    }

    // Memberwise init for layout code that creates nodes programmatically
    init(scheduleid: Int, phasename: String, status: String,
         startdate: String? = nil, enddate: String? = nil,
         x: CGFloat? = nil, y: CGFloat? = nil,
         exp_startdate: String? = nil, exp_enddate: String? = nil,
         depends_on_scheduleid: [Int]? = nil,
         completion_percentage: Double? = nil,
         synthetic: Bool? = nil,
         task_id: String? = nil,
         property_id: String? = nil) {
        self.scheduleid            = scheduleid
        self.phasename             = phasename
        self.status                = status
        self.startdate             = startdate
        self.enddate               = enddate
        self.x                     = x
        self.y                     = y
        self.exp_startdate         = exp_startdate
        self.exp_enddate           = exp_enddate
        self.depends_on_scheduleid = depends_on_scheduleid
        self.completion_percentage = completion_percentage
        self.synthetic             = synthetic
        self.task_id               = task_id
        self.property_id           = property_id
    }

    var id: Int { scheduleid }

    var isSynthetic: Bool { synthetic ?? false }
}

struct WorkflowScheduleResponse: Codable {
    let schedule: [WorkflowScheduleItem]?
}

struct WorkflowEdge: Identifiable, Hashable {
    let id = UUID()
    let from: Int
    let to: Int
}

struct WorkflowHoldLogItem: Codable, Identifiable {
    let id = UUID()

    let phasename: String?
    let hold_date: String?
    let resume_date: String?
    let hold_reason: String?
    let resume_reason: String?
    let hold_by_email: String?
    let resumed_by_email: String?
    let hold_type: String?

    enum CodingKeys: String, CodingKey {
        case phasename, hold_date, resume_date
        case hold_reason, resume_reason
        case hold_by_email, resumed_by_email, hold_type
    }
}

struct WorkflowUserLite: Codable {
    let email: String?
    let first_name: String?
    let last_name: String?
    let job_title: String?
    let employee_code: String?
    let phone_number: String?
}// MARK: - Theme

struct WorkflowStatusTheme {
    let bg: Color
    let border: Color
    let accent: Color
}

enum WorkflowModalType {
    case hold
    case resume
}

// MARK: - ViewModel

final class TaskWorkFlowViewModel: ObservableObject {
    @Published var schedule: [WorkflowScheduleItem] = []
    @Published var edges: [WorkflowEdge] = []
    @Published var isLoading: Bool = false
    @Published var canvasSize: CGSize = CGSize(width: 1600, height: 1600)

    @Published var selectedTask: WorkflowScheduleItem? = nil
    @Published var modalType: WorkflowModalType? = nil
    @Published var reason: String = ""
    @Published var reasonType: String = ""

    @Published var holdLogs: [WorkflowHoldLogItem] = []
    @Published var holdTypeCounts: [String: Int] = [:]
    @Published var holdDrawerOpen: Bool = false

    @Published var blockedTasks: Set<Int> = []
    @Published var alertMessage: String? = nil
    @Published var showTaskFormFor: WorkflowScheduleItem? = nil

    private let nodeWidth: CGFloat  = 280
    private let nodeHeight: CGFloat = 160
    private let xSpacing: CGFloat   = 340
    private let ySpacing: CGFloat   = 240

    let propertyId: String
    let user: WorkflowUserLite?

    // Store the raw JSON so we can pass it back to TaskManagementFormView
    private(set) var userDetailsJSON: String?

    init(propertyId: String, userDetailsJSON: String? = nil) {
        self.propertyId      = propertyId
        self.userDetailsJSON = userDetailsJSON
        if let userDetailsJSON,
           let data   = userDetailsJSON.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(WorkflowUserLite.self, from: data) {
            self.user = parsed
        } else {
            self.user = nil
        }
    }

    var statusThemes: [String: WorkflowStatusTheme] {
        [
            "completed": WorkflowStatusTheme(
                bg: Color.workflowHex("#EAF7ED"),
                border: Color.workflowHex("#B7E0BB"),
                accent: Color.workflowHex("#22C55E")
            ),
            "in progress": WorkflowStatusTheme(
                bg: Color.workflowHex("#E3F2FF"),
                border: Color.workflowHex("#A8D4F7"),
                accent: Color.workflowHex("#3B82F6")
            ),
            "inprogress": WorkflowStatusTheme(
                bg: Color.workflowHex("#E3F2FF"),
                border: Color.workflowHex("#A8D4F7"),
                accent: Color.workflowHex("#3B82F6")
            ),
            "pending": WorkflowStatusTheme(
                bg: Color.workflowHex("#F0E6FF"),
                border: Color.workflowHex("#D9BDEB"),
                accent: Color.workflowHex("#8B5CF6")
            ),
            "hold": WorkflowStatusTheme(
                bg: Color.workflowHex("#FFF8D6"),
                border: Color.workflowHex("#FFECA8"),
                accent: Color.workflowHex("#F59E0B")
            ),
            "on hold": WorkflowStatusTheme(
                bg: Color.workflowHex("#FFF8D6"),
                border: Color.workflowHex("#FFECA8"),
                accent: Color.workflowHex("#F59E0B")
            ),
            "unknown": WorkflowStatusTheme(
                bg: Color.workflowHex("#F2F2F2"),
                border: Color.workflowHex("#DDDDDD"),
                accent: Color.workflowHex("#9CA3AF")
            )
        ]
    }

    var projectSummary: (progress: Int, plannedStart: String, actualEnd: String) {
        guard !schedule.isEmpty else { return (0, "—", "—") }
        let realTasks = schedule.filter { !$0.isSynthetic }
        guard !realTasks.isEmpty else { return (0, "—", "—") }

        var totalCompletion: Double = 0
        var minPlannedStart: Date?
        var maxActualEnd: Date?

        for task in realTasks {
            let status = task.status.lowercased()
            totalCompletion += status.contains("complete") ? 100 : (task.completion_percentage ?? 0)

            if let s = task.exp_startdate, let d = Self.parseDate(s) {
                if minPlannedStart == nil || d < minPlannedStart! { minPlannedStart = d }
            }
            if let s = task.enddate, let d = Self.parseDate(s) {
                if maxActualEnd == nil || d > maxActualEnd! { maxActualEnd = d }
            }
        }

        return (
            Int(round(totalCompletion / Double(realTasks.count))),
            minPlannedStart.map { Self.displayDate($0) } ?? "—",
            maxActualEnd.map    { Self.displayDate($0) } ?? "—"
        )
    }

    func loadInitial() {
        Task { await fetchScheduleAndNotes() }
    }

    func recomputeBlockedTasks() {
        guard !schedule.isEmpty, !edges.isEmpty else { blockedTasks = []; return }

        func isOnHold(_ status: String?) -> Bool {
            let k = (status ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            return k == "on hold" || k == "hold"
        }

        var childMap: [Int: [Int]] = [:]
        for edge in edges { childMap[edge.from, default: []].append(edge.to) }

        let holdIds = schedule.filter { isOnHold($0.status) }.map { $0.scheduleid }
        var blocked = Set<Int>()

        for h in holdIds {
            var stack = childMap[h] ?? []
            while !stack.isEmpty {
                let cur = stack.removeLast()
                if blocked.contains(cur) { continue }
                blocked.insert(cur)
                stack.append(contentsOf: childMap[cur] ?? [])
            }
        }
        blockedTasks = blocked
    }

    @MainActor
    func fetchScheduleAndNotes() async {
        isLoading = true
        defer { isLoading = false }

        guard let url = URL(string: "https://test.datso.io/properties/\(propertyId)/schedule") else {
            alertMessage = "Invalid schedule URL"; return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded   = try JSONDecoder().decode(WorkflowScheduleResponse.self, from: data)
            guard let rawSchedule = decoded.schedule else {
                print("Schedule API returned nil schedule"); return
            }

            var nodeMap:     [Int: WorkflowScheduleItem] = [:]
            var childrenMap: [Int: [Int]] = [:]

            for item in rawSchedule {
                nodeMap[item.scheduleid] = item
                for dep in item.depends_on_scheduleid ?? [] {
                    childrenMap[dep, default: []].append(item.scheduleid)
                }
            }

            var positioned: [WorkflowScheduleItem] = []
            var visited = Set<Int>()

            func layout(_ id: Int, _ x: CGFloat, _ y: CGFloat) {
                guard !visited.contains(id), var node = nodeMap[id] else { return }
                visited.insert(id)
                node.x = x
                node.y = y
                positioned.append(node)
                let children = childrenMap[id] ?? []
                for (idx, childId) in children.enumerated() {
                    let childX = x + CGFloat(idx) * xSpacing - (CGFloat(children.count - 1) * xSpacing) / 2
                    layout(childId, childX, y + ySpacing)
                }
            }

            let roots          = rawSchedule.filter { ($0.depends_on_scheduleid ?? []).isEmpty }
            let initialXOffset: CGFloat = 120
            let initialYOffset: CGFloat = 80

            for (i, root) in roots.enumerated() {
                layout(root.scheduleid, initialXOffset + CGFloat(i) * xSpacing, initialYOffset)
            }

            let edgeList: [WorkflowEdge] = rawSchedule.flatMap { item in
                (item.depends_on_scheduleid ?? []).map { dep in WorkflowEdge(from: dep, to: item.scheduleid) }
            }

            let maxX = max(1600, positioned.map { ($0.x ?? 0) + nodeWidth + 400 }.max() ?? 1600)
            let maxY = max(1600, positioned.map { ($0.y ?? 0) + nodeHeight + 400 }.max() ?? 1600)

            self.schedule   = positioned
            self.edges      = edgeList
            self.canvasSize = CGSize(width: maxX, height: maxY)
            self.recomputeBlockedTasks()

        } catch {
            alertMessage = "Failed to fetch schedule: \(error.localizedDescription)"
        }
    }

    @MainActor
    func fetchHoldLogs() async {
        guard let url = URL(string: "https://test.datso.io/holds/\(propertyId)") else {
            alertMessage = "Invalid hold logs URL"; return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let logs = try JSONDecoder().decode([WorkflowHoldLogItem].self, from: data)
            var counts: [String: Int] = [:]
            for log in logs { counts[log.hold_type ?? "Other", default: 0] += 1 }
            holdLogs        = logs
            holdTypeCounts  = counts
            holdDrawerOpen  = true
        } catch {
            alertMessage = "Could not fetch logs: \(error.localizedDescription)"
        }
    }

    @MainActor
    func handleHoldResumeAction() async {
        if reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
           (modalType == .hold && reasonType.isEmpty) {
            alertMessage = "Please fill in all fields."; return
        }
        guard let selectedTask else { alertMessage = "No task selected."; return }

        let endpoint = (modalType == .hold) ? "hold-schedule" : "resume-schedule"
        guard let url = URL(string: "https://test.datso.io/\(endpoint)") else {
            alertMessage = "Invalid action URL"; return
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var fields: [String: String] = [
            "scheduleid": "\(selectedTask.scheduleid)",
            "propertyid": propertyId
        ]
        if modalType == .hold {
            fields["hold_type"]     = reasonType
            fields["hold_reason"]   = reason
            fields["hold_by_email"] = user?.email ?? ""
        } else {
            fields["resume_reason"]      = reason
            fields["resumed_by_email"]   = user?.email ?? ""
        }

        request.httpBody = makeMultipartBody(fields: fields, boundary: boundary)

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                modalType = nil; reason = ""; reasonType = ""; self.selectedTask = nil
                await fetchScheduleAndNotes()
            } else {
                alertMessage = "Action failed. Server returned an error."
            }
        } catch {
            alertMessage = "Action failed: \(error.localizedDescription)"
        }
    }

    func openTaskForm(_ item: WorkflowScheduleItem) {
        if item.isSynthetic { return }
        if blockedTasks.contains(item.scheduleid) {
            alertMessage = "This task is locked because a previous phase is on hold. Please resume that phase first."
            return
        }
        showTaskFormFor = item
    }

    func openTaskMenu(_ item: WorkflowScheduleItem) {
        if blockedTasks.contains(item.scheduleid) {
            alertMessage = "Upcoming phases cannot be modified while parent tasks are on hold."
            return
        }
        selectedTask = item
        modalType = item.status.lowercased().contains("hold") ? .resume : .hold
    }

    func theme(for status: String) -> WorkflowStatusTheme {
        statusThemes[status.lowercased()] ?? statusThemes["unknown"]!
    }

    func formatDate(_ value: String?) -> String {
        guard let value, let date = Self.parseDate(value) else { return "—" }
        return Self.displayDate(date)
    }

    func calculateDuration(hold: String?, resume: String?) -> String {
        guard let hold, let resume,
              let h = Self.parseDate(hold), let r = Self.parseDate(resume)
        else { return "Same Day" }
        let days = Calendar.current.dateComponents([.day], from: h, to: r).day ?? 0
        return days == 0 ? "Same Day" : "\(days) Day(s)"
    }

    // MARK: Build TaskManagementFormRouteParams from a node
    func routeParams(for item: WorkflowScheduleItem) -> TaskManagementFormRouteParams {
        // Encode the schedule item as a Schedule struct JSON for TaskManagementFormView
        let scheduleObj = Schedule(
            scheduleid:  item.scheduleid,
            phasename:   item.phasename,
            status:      item.status,
            remarks:     "",
            startdate:   item.startdate  ?? item.exp_startdate ?? "",
            enddate:     item.enddate    ?? item.exp_enddate   ?? "",
            property_id: item.property_id ?? propertyId,
            task_id:     item.task_id
        )
        let scheduleJSON = (try? String(data: JSONEncoder().encode(scheduleObj), encoding: .utf8))

        return TaskManagementFormRouteParams(
            propertyId:      item.property_id ?? propertyId,
            schedule_id:     "\(item.scheduleid)",
            schedule:        scheduleJSON,
            fromNotification: "0",
            first_name:      user?.first_name,
            last_name:       user?.last_name,
            email:           user?.email,
            job_title:       user?.job_title,
            employee_code:   user?.employee_code,
            phone_number:    user?.phone_number,
            projectId:       propertyId,
            propertyName:    propertyId,
            projectLocation: nil
        )
    }

    private static func parseDate(_ value: String) -> Date? {
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd"
        ]
        for format in formats {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            if let d = f.date(from: value) { return d }
        }
        return ISO8601DateFormatter().date(from: value)
    }

    private static func displayDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        return f.string(from: date)
    }

    private func makeMultipartBody(fields: [String: String], boundary: String) -> Data {
        var body = Data()
        for (key, value) in fields {
            body.appendString("--\(boundary)\r\n")
            body.appendString("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n")
            body.appendString("\(value)\r\n")
        }
        body.appendString("--\(boundary)--\r\n")
        return body
    }
}

// MARK: - Main View

struct TaskWorkflowView: View {
    @StateObject private var viewModel: TaskWorkFlowViewModel
    @State private var showActionSheetForTask: WorkflowScheduleItem? = nil

    private let nodeWidth:  CGFloat = 280
    private let nodeHeight: CGFloat = 160

    init(propertyId: String, userDetailsJSON: String? = nil) {
        _viewModel = StateObject(
            wrappedValue: TaskWorkFlowViewModel(
                propertyId: propertyId,
                userDetailsJSON: userDetailsJSON
            )
        )
    }

    var body: some View {
        ZStack {
            Color.workflowHex("#F9FAFB").ignoresSafeArea()

            VStack(spacing: 0) {
                headerView

                ZStack(alignment: .bottomTrailing) {
                    canvasView

                    zoomControls
                        .padding(.trailing, 20)
                        .padding(.bottom, 30)
                }
            }

            if viewModel.isLoading {
                Color.black.opacity(0.08).ignoresSafeArea()
                ProgressView().scaleEffect(1.2)
            }
        }
        .task { viewModel.loadInitial() }
        .alert("Notice",
               isPresented: Binding<Bool>(
                get: { viewModel.alertMessage != nil },
                set: { if !$0 { viewModel.alertMessage = nil } }
               )
        ) {
            Button("OK", role: .cancel) { viewModel.alertMessage = nil }
        } message: {
            Text(viewModel.alertMessage ?? "")
        }
        .confirmationDialog(
            "Task Actions",
            isPresented: Binding<Bool>(
                get: { showActionSheetForTask != nil },
                set: { if !$0 { showActionSheetForTask = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let task = showActionSheetForTask {
                let isOnHold = task.status.lowercased().contains("hold")
                Button(isOnHold ? "Resume Task" : "Hold Task") {
                    viewModel.openTaskMenu(task)
                    showActionSheetForTask = nil
                }
                Button("Cancel", role: .cancel) { showActionSheetForTask = nil }
            }
        }
        .sheet(
            isPresented: Binding<Bool>(
                get: { viewModel.modalType != nil },
                set: { if !$0 {
                    viewModel.modalType    = nil
                    viewModel.reason       = ""
                    viewModel.reasonType   = ""
                    viewModel.selectedTask = nil
                }}
            )
        ) {
            holdResumeSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(
            isPresented: Binding<Bool>(
                get: { viewModel.holdDrawerOpen },
                set: { viewModel.holdDrawerOpen = $0 }
            )
        ) {
            logsDrawer
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        // FIX: Replace placeholder with real TaskManagementFormView
        .fullScreenCover(item: Binding<WorkflowScheduleItem?>(
            get: { viewModel.showTaskFormFor },
            set: { viewModel.showTaskFormFor = $0 }
        )) { item in
            TaskManagementFormView(
                params: viewModel.routeParams(for: item),
                onBack: {
                    viewModel.showTaskFormFor = nil
                    // Refresh the workflow so status badges update after edits
                    Task { await viewModel.fetchScheduleAndNotes() }
                },
                onHome: {
                    viewModel.showTaskFormFor = nil
                },
                onNavigateSection: { sectionId, propId, projId, propName, userDetails in
                    // Handle cross-section navigation from inside the task form.
                    // Dismiss the form first; the parent can handle routing.
                    viewModel.showTaskFormFor = nil
                }
            )
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Workflow Progress")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.gray)

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PLANNED START")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.gray.opacity(0.9))
                        Text(viewModel.projectSummary.plannedStart)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.black.opacity(0.85))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ACTUAL END")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.gray.opacity(0.9))
                        Text(viewModel.projectSummary.actualEnd)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.black.opacity(0.85))
                    }
                }
            }

            Spacer()

            HStack(spacing: 12) {
                CircleButton(systemName: "arrow.clockwise") {
                    Task { await viewModel.fetchScheduleAndNotes() }
                }
                CircleButton(systemName: "list.bullet") {
                    Task { await viewModel.fetchHoldLogs() }
                }
            }
        }
        .padding(20)
        .background(Color.white)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.workflowHex("#F3F4F6")).frame(height: 1)
        }
    }

    // MARK: - Canvas

    private var canvasView: some View {
        ZoomableScrollView(
            contentSize: viewModel.canvasSize,
            initialZoom: 0.8,
            minZoom: 0.2,
            maxZoom: 2.5
        ) {
            ZStack(alignment: .topLeading) {
                Color.workflowHex("#F9FAFB")
                    .frame(width: viewModel.canvasSize.width, height: viewModel.canvasSize.height)

                WorkflowEdgesView(
                    schedule:   viewModel.schedule,
                    edges:      viewModel.edges,
                    nodeWidth:  nodeWidth,
                    nodeHeight: nodeHeight
                )
                .frame(width: viewModel.canvasSize.width, height: viewModel.canvasSize.height)

                ForEach(viewModel.schedule) { item in
                    let isBlocked = viewModel.blockedTasks.contains(item.scheduleid)
                    let theme     = viewModel.theme(for: item.status)

                    TaskNodeCard(
                        item:       item,
                        isBlocked:  isBlocked,
                        theme:      theme,
                        formatDate: viewModel.formatDate,
                        onTap:  { viewModel.openTaskForm(item) },
                        onMenu: { showActionSheetForTask = item }
                    )
                    .frame(width: nodeWidth, height: nodeHeight)
                    .position(
                        x: (item.x ?? 0) + nodeWidth  / 2,
                        y: (item.y ?? 0) + nodeHeight / 2
                    )
                }
            }
            .frame(width: viewModel.canvasSize.width, height: viewModel.canvasSize.height)
        }
        .background(Color.workflowHex("#F9FAFB"))
    }

    private var zoomControls: some View {
        VStack(spacing: 10) {
            ZoomActionButton(symbol: "plus")
            ZoomActionButton(symbol: "minus")
        }
    }

    // MARK: - Hold / Resume Sheet

    private var holdResumeSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(viewModel.modalType == .hold ? "Hold Task" : "Resume Task")
                .font(.system(size: 20, weight: .heavy))
                .foregroundColor(.black)

            Text(viewModel.selectedTask?.phasename ?? "")
                .font(.system(size: 13))
                .foregroundColor(.gray)

            if viewModel.modalType == .hold {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Hold Type")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.gray)

                    Picker("Select Hold Type", selection: $viewModel.reasonType) {
                        Text("Select Hold Type").tag("")
                        Text("Customer").tag("Customer")
                        Text("Avenue").tag("Avenue")
                    }
                    .pickerStyle(.menu)
                    .padding()
                    .background(Color.workflowHex("#F9FAFB"))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.workflowHex("#E5E7EB"), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Reason")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.gray)

                TextEditor(text: $viewModel.reason)
                    .frame(height: 100)
                    .padding(10)
                    .background(Color.workflowHex("#F9FAFB"))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.workflowHex("#E5E7EB"), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            HStack {
                Spacer()
                Button {
                    viewModel.modalType = nil; viewModel.reason = ""
                    viewModel.reasonType = ""; viewModel.selectedTask = nil
                } label: {
                    Text("Cancel")
                        .foregroundColor(.black)
                        .frame(minWidth: 90)
                        .padding(.vertical, 12).padding(.horizontal, 20)
                        .background(Color.workflowHex("#F3F4F6"))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Button {
                    Task { await viewModel.handleHoldResumeAction() }
                } label: {
                    Text("Submit")
                        .fontWeight(.bold).foregroundColor(.white)
                        .frame(minWidth: 90)
                        .padding(.vertical, 12).padding(.horizontal, 20)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(24)
        .background(Color.white)
    }

    // MARK: - Logs Drawer

    private var logsDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Capsule()
                .fill(Color.gray.opacity(0.3))
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity).padding(.top, 6)

            HStack {
                Text("Hold Logs Summary")
                    .font(.system(size: 18, weight: .semibold)).foregroundColor(.black)
                Spacer()
                Button { viewModel.holdDrawerOpen = false } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .bold)).foregroundColor(.black).padding(8)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(viewModel.holdTypeCounts.keys.sorted()), id: \.self) { key in
                        VStack(spacing: 6) {
                            Text(key).font(.system(size: 12)).foregroundColor(.gray)
                            Text("\(viewModel.holdTypeCounts[key] ?? 0)")
                                .font(.system(size: 15, weight: .heavy)).foregroundColor(.black)
                        }
                        .frame(minWidth: 110).padding(15)
                        .background(Color.workflowHex("#F3F4F6"))
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                    }
                }
            }

            ScrollView {
                LazyVStack(spacing: 15) {
                    ForEach(viewModel.holdLogs) { log in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("🏗️ \(log.phasename ?? "Unknown Phase")")
                                .font(.system(size: 13, weight: .bold)).foregroundColor(.black)
                            logRow("📅 Hold:",     viewModel.formatDate(log.hold_date))
                            logRow("✅ Resume:",   viewModel.formatDate(log.resume_date))
                            logRow("⌛ Duration:", viewModel.calculateDuration(hold: log.hold_date, resume: log.resume_date))
                            logRow("✍️ Reason:",  log.hold_reason ?? log.resume_reason ?? "—")
                            logRow("📧 By:",       log.hold_by_email ?? log.resumed_by_email ?? "—")
                        }
                        .padding(15)
                        .background(Color.workflowHex("#F9FAFB"))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.workflowHex("#EEEEEE"), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(24).background(Color.white)
    }

    private func logRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.system(size: 11, weight: .semibold)).foregroundColor(.gray)
                .frame(width: 90, alignment: .leading)
            Text(value)
                .font(.system(size: 11)).foregroundColor(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Node Card

struct TaskNodeCard: View {
    let item: WorkflowScheduleItem
    let isBlocked: Bool
    let theme: WorkflowStatusTheme
    let formatDate: (String?) -> String
    let onTap: () -> Void
    let onMenu: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.bg)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(isBlocked ? Color.workflowHex("#D1D5DB") : theme.border, lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 2)

            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(isBlocked ? Color.workflowHex("#9CA3AF") : theme.accent)
                    .frame(width: 4).padding(.vertical, 15)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Text(item.phasename)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.black).lineLimit(2)
                    Spacer()
                    if !isBlocked {
                        Button(action: onMenu) {
                            Image(systemName: "ellipsis")
                                .rotationEffect(.degrees(90))
                                .foregroundColor(.black).padding(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 15)

                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 8, alignment: .leading),
                    GridItem(.flexible(), spacing: 8, alignment: .leading)
                ], alignment: .leading, spacing: 12) {
                    dateItem("PLANNED START", formatDate(item.exp_startdate))
                    dateItem("PLANNED END",   formatDate(item.exp_enddate))
                    dateItem("ACTUAL START",  formatDate(item.startdate))
                    dateItem("ACTUAL END",    formatDate(item.enddate))
                }

                Spacer()
            }
            .padding(16)

            if isBlocked {
                RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.6))
                VStack(spacing: 4) {
                    Image(systemName: "lock.fill").foregroundColor(Color.workflowHex("#4B5563"))
                    Text("Waiting on parent hold")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color.workflowHex("#4B5563"))
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { onTap() }
    }

    private func dateItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundColor(.black)
            Text(value).font(.system(size: 11, weight: .semibold)).foregroundColor(.black)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Edges

struct WorkflowEdgesView: View {
    let schedule: [WorkflowScheduleItem]
    let edges: [WorkflowEdge]
    let nodeWidth: CGFloat
    let nodeHeight: CGFloat

    var body: some View {
        Canvas { context, _ in
            for edge in edges {
                guard
                    let from = schedule.first(where: { $0.scheduleid == edge.from }),
                    let to   = schedule.first(where: { $0.scheduleid == edge.to }),
                    let fromX = from.x, let fromY = from.y,
                    let toX   = to.x,   let toY   = to.y
                else { continue }

                let x1 = fromX + nodeWidth / 2;  let y1 = fromY + nodeHeight
                let x2 = toX   + nodeWidth / 2;  let y2 = toY
                let midY = y1 + (y2 - y1) / 2

                var path = Path()
                path.move(to: CGPoint(x: x1, y: y1))
                path.addLine(to: CGPoint(x: x1, y: midY))
                path.addLine(to: CGPoint(x: x2, y: midY))
                path.addLine(to: CGPoint(x: x2, y: y2))

                context.stroke(path, with: .color(Color.workflowHex("#CBD5E1")), lineWidth: 2)
                let arrowRect = CGRect(x: x2 - 4, y: y2 - 6, width: 8, height: 8)
                context.fill(Path(ellipseIn: arrowRect), with: .color(Color.workflowHex("#CBD5E1")))
            }
        }
    }
}

// MARK: - Zoomable Scroll View

struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    let content: Content
    let contentSize: CGSize
    let initialZoom: CGFloat
    let minZoom: CGFloat
    let maxZoom: CGFloat

    init(
        contentSize: CGSize,
        initialZoom: CGFloat = 0.8,
        minZoom: CGFloat = 0.2,
        maxZoom: CGFloat = 2.5,
        @ViewBuilder content: () -> Content
    ) {
        self.content     = content()
        self.contentSize = contentSize
        self.initialZoom = initialZoom
        self.minZoom     = minZoom
        self.maxZoom     = maxZoom
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(hostingController: UIHostingController(rootView: content))
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = minZoom
        scrollView.maximumZoomScale = maxZoom
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceVertical   = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.showsVerticalScrollIndicator   = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear

        let hostedView = context.coordinator.hostingController.view!
        hostedView.backgroundColor = .clear
        hostedView.frame = CGRect(origin: .zero, size: contentSize)
        hostedView.autoresizingMask = []
        hostedView.translatesAutoresizingMaskIntoConstraints = true

        scrollView.addSubview(hostedView)
        scrollView.contentSize = contentSize

        DispatchQueue.main.async {
            scrollView.setZoomScale(initialZoom, animated: false)
            scrollView.setContentOffset(.zero, animated: false)
        }

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.hostingController.rootView = content
        let hostedView = context.coordinator.hostingController.view!
        hostedView.frame = CGRect(origin: .zero, size: contentSize)
        uiView.contentSize = contentSize
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let hostingController: UIHostingController<Content>
        init(hostingController: UIHostingController<Content>) {
            self.hostingController = hostingController
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { hostingController.view }
    }
}

// MARK: - Reusable Controls

struct CircleButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.black)
                .frame(width: 44, height: 44)
                .background(Color.workflowHex("#F3F4F6"))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct ZoomActionButton: View {
    let symbol: String

    var body: some View {
        Button(action: {}) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(.black)
                .frame(width: 48, height: 48)
                .background(Color.white)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(false)
    }
}

// MARK: - Helpers

extension Color {
    static func workflowHex(_ hex: String) -> Color {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, ((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }

        return Color(.sRGB,
                     red:     Double(r) / 255,
                     green:   Double(g) / 255,
                     blue:    Double(b) / 255,
                     opacity: Double(a) / 255)
    }
}

extension Data {
    mutating func appendString(_ string: String) {
        if let data = string.data(using: .utf8) { append(data) }
    }
}
