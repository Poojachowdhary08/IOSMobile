import SwiftUI
import Foundation
import Combine

#if os(iOS)
import PhotosUI
import UIKit
#endif

// MARK: - Models

// Use the existing ProjectOption defined elsewhere in your project (MasterItemsView.swift).
// Do NOT redeclare it here.

// Payload to your backend
private struct RaiseIssuePayload: Codable {
    let employee_code: String
    let reporter_first_name: String
    let reporter_last_name: String
    let reporter_email: String

    let project_id: String
    let project_name: String
    let property_id: String
    let property_name: String

    let issue_type: String
    let severity: String
    let priority: String
    let title: String
    let description: String
    let due_date: String?          // "yyyy-MM-dd"

    // Optional extras
    let phase_name: String?
    let assigned_to_employee_codes: [String]?

    // Filenames only (metadata); real upload can be added later
    let attachments: [String]?
}

private struct SimpleResponse: Codable {
    let success: Bool?
    let detail: String?
    let message: String?
}

// MARK: - Networking

private enum RaiseIssueService {
    static func fetchProjects(employeeCode: String) async throws -> [ProjectOption] {
        let safe = employeeCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? employeeCode
        let url = URL(string: "https://prod.datso.io/employee-project/\(safe)")!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        var list: [[String: Any]] = []
        if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            list = arr
        } else if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let arr = obj["projects"] as? [[String: Any]] {
            list = arr
        }

        return list.compactMap { p in
            let key = String(describing: p["project_id"] ?? p["projectId"] ?? p["id"] ?? "")
            let label = String(describing: p["project_name"] ?? p["projectName"] ?? p["name"] ?? "")
            guard !key.isEmpty, !label.isEmpty else { return nil }
            return ProjectOption(key: key, label: label)
        }
    }

    static func fetchProperties(projectId: String, employeeCode: String) async throws -> [ProjectOption] {
        let safeP = projectId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? projectId
        let safeE = employeeCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? employeeCode
        let url = URL(string: "https://prod.datso.io/employee-properties/\(safeP)/\(safeE)")!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        var list: [[String: Any]] = []
        if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            list = arr
        } else if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let arr = obj["properties"] as? [[String: Any]] {
            list = arr
        }

        return list.compactMap { p in
            let key = String(describing: p["propertyid"] ?? p["property_id"] ?? p["id"] ?? p["code"] ?? "")
            let label = String(describing: p["name"] ?? p["property_name"] ?? p["title"] ?? "Unnamed Property")
            guard !key.isEmpty, !label.isEmpty else { return nil }
            return ProjectOption(key: key, label: label)
        }
    }

    static func fetchPhases(propertyId: String) async throws -> [String] {
        let url = URL(string: "https://prod.datso.io/properties/\(propertyId)/schedule")!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        let arr = (json?["schedule"] as? [[String: Any]]) ?? []
        return arr.compactMap { $0["phasename"] as? String }.filter { !$0.isEmpty }
    }

    static func fetchAssignedEmployees(propertyId: String) async throws -> [(code: String, label: String)] {
        let url = URL(string: "https://prod.datso.io/assigned-employees/\(propertyId)")!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        let arr = (json?["employees"] as? [[String: Any]]) ?? []
        return arr.compactMap { emp in
            guard let codeAny = emp["employee_code"] else { return nil }
            let code = String(describing: codeAny)
            guard !code.isEmpty else { return nil }
            let full = String(describing: emp["full_name"] ?? code)
            return (code, "\(full) (\(code))")
        }
    }

    static func submit(_ payload: RaiseIssuePayload) async throws -> SimpleResponse {
        let url = URL(string: "https://prod.datso.io/tickets/raise")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        let decoded = (try? JSONDecoder().decode(SimpleResponse.self, from: data))
        if (200..<300).contains(http.statusCode) {
            return decoded ?? SimpleResponse(success: true, detail: "Issue raised.", message: nil)
        } else {
            return decoded ?? SimpleResponse(success: false, detail: "Failed to raise issue.", message: nil)
        }
    }
}

// MARK: - ViewModel

@MainActor
final class RaiseIssueVM: ObservableObject {
    // Inputs
    let firstName: String
    let lastName: String
    let email: String
    let employeeCode: String

    // Project & Property
    @Published var projectId: String = ""
    @Published var projectName: String = "Select Project"
    @Published var propertyId: String = ""
    @Published var propertyName: String = "Select Property"
    @Published var projectOptions: [ProjectOption] = []
    @Published var propertyOptions: [ProjectOption] = []

    // Phase + Engineers
    @Published var phases: [String] = []
    @Published var selectedPhase: String = ""
    @Published var availableEngineers: [(code: String, label: String)] = []
    @Published var assignedEngineerCodes: [String] = []
    @Published var assignedEngineerLabels: [String] = []

    // Form fields
    @Published var issueType: String = "General"
    @Published var severity: String = "Minor"
    @Published var priority: String = "Medium"
    @Published var title: String = ""
    @Published var description: String = ""
    @Published var dueDate: Date = Date()

    // Attachments (filenames only)
    @Published var attachmentNames: [String] = []

    // UI state
    @Published var isLoading = false
    @Published var showAlert = false
    @Published var alertMessage = ""
    @Published var dismissOnOK = false

    init(firstName: String, lastName: String, email: String, employeeCode: String) {
        self.firstName = firstName
        self.lastName = lastName
        self.email = email
        self.employeeCode = employeeCode
    }

    func onAppear() {
        Task { await loadProjects() }
    }

    func loadProjects() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let opts = try await RaiseIssueService.fetchProjects(employeeCode: employeeCode)
            self.projectOptions = opts
            if opts.count == 1 { setProject(opts[0]) }
        } catch {
            notify("Failed to load projects.")
        }
    }

    func loadProperties(for project: ProjectOption) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let opts = try await RaiseIssueService.fetchProperties(projectId: project.key, employeeCode: employeeCode)
            self.propertyOptions = opts
            if opts.count == 1 { setProperty(opts[0]) }
        } catch {
            notify("Failed to load properties.")
        }
    }

    func setProject(_ opt: ProjectOption) {
        self.projectId = opt.key
        self.projectName = opt.label
        // Reset property & child data
        self.propertyId = ""
        self.propertyName = "Select Property"
        self.propertyOptions = []
        self.phases = []
        self.selectedPhase = ""
        self.availableEngineers = []
        self.assignedEngineerCodes = []
        self.assignedEngineerLabels = []
        Task { await loadProperties(for: opt) }
    }

    func setProperty(_ opt: ProjectOption) {
        self.propertyId = opt.key
        self.propertyName = opt.label
        Task { await loadPhasesAndEngineers() }
    }

    private func loadPhasesAndEngineers() async {
        guard !propertyId.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            async let p = RaiseIssueService.fetchPhases(propertyId: propertyId)
            async let e = RaiseIssueService.fetchAssignedEmployees(propertyId: propertyId)
            let (phaseList, engList) = try await (p, e)
            self.phases = phaseList
            self.availableEngineers = engList
        } catch {
            // ignore: keep UI usable
        }
    }

    // Engineer selection
    func addEngineer(code: String) {
        guard let item = availableEngineers.first(where: { $0.code == code }) else { return }
        guard !assignedEngineerCodes.contains(code) else { return }
        assignedEngineerCodes.append(item.code)
        assignedEngineerLabels.append(item.label)
    }
    func removeEngineer(at index: Int) {
        guard assignedEngineerCodes.indices.contains(index) else { return }
        assignedEngineerCodes.remove(at: index)
        assignedEngineerLabels.remove(at: index)
    }

    var isValid: Bool {
        !projectId.isEmpty &&
        !propertyId.isEmpty &&
        !issueType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !severity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !priority.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func submit() async {
        guard isValid else { notify("Please fill all required fields."); return }
        isLoading = true
        defer { isLoading = false }

        let due: String = {
            let f = DateFormatter()
            f.calendar = Calendar(identifier: .gregorian)
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: dueDate)
        }()

        let payload = RaiseIssuePayload(
            employee_code: employeeCode,
            reporter_first_name: firstName,
            reporter_last_name: lastName,
            reporter_email: email,
            project_id: projectId,
            project_name: projectName,
            property_id: propertyId,
            property_name: propertyName,
            issue_type: issueType,
            severity: severity,
            priority: priority,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            due_date: due,
            phase_name: selectedPhase.isEmpty ? nil : selectedPhase,
            assigned_to_employee_codes: assignedEngineerCodes.isEmpty ? nil : assignedEngineerCodes,
            attachments: attachmentNames.isEmpty ? nil : attachmentNames
        )

        do {
            let resp = try await RaiseIssueService.submit(payload)
            if resp.success == true {
                notify(resp.detail ?? resp.message ?? "Issue raised successfully.", dismiss: true)
            } else {
                notify(resp.detail ?? resp.message ?? "Failed to raise issue.")
            }
        } catch {
            notify("An error occurred while submitting the issue.")
        }
    }

    func notify(_ msg: String, dismiss: Bool = false) {
        alertMessage = msg
        dismissOnOK = dismiss
        showAlert = true
    }
}

// MARK: - View

struct RaiseIssueView: View {
    // Inputs
    let firstName: String
    let lastName: String
    let email: String
    let employeeCode: String

    @StateObject private var vm: RaiseIssueVM
    @Environment(\.dismiss) private var dismiss

    init(firstName: String, lastName: String, email: String, employeeCode: String) {
        self.firstName = firstName
        self.lastName = lastName
        self.email = email
        self.employeeCode = employeeCode
        _vm = StateObject(wrappedValue: RaiseIssueVM(firstName: firstName, lastName: lastName, email: email, employeeCode: employeeCode))
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(spacing: 16) {
                    // Project
                    LabeledMenu(
                        title: "Project",
                        display: vm.projectName,
                        options: vm.projectOptions.map { ($0.key, $0.label) },
                        onSelectKey: { key in
                            if let opt = vm.projectOptions.first(where: { $0.key == key }) {
                                vm.setProject(opt)
                            }
                        }
                    )
                    .task { await vm.loadProjects() }

                    // Property
                    LabeledMenu(
                        title: "Property",
                        display: vm.propertyName,
                        options: vm.propertyOptions.map { ($0.key, $0.label) },
                        onSelectKey: { key in
                            if let opt = vm.propertyOptions.first(where: { $0.key == key }) {
                                vm.setProperty(opt)
                            }
                        }
                    )

                    // Phase Name
                    LabeledMenu(
                        title: "Phase Name",
                        display: vm.selectedPhase.isEmpty ? "Select Phase" : vm.selectedPhase,
                        options: vm.phases.map { ($0, $0) },
                        onSelectKey: { key in vm.selectedPhase = key }
                    )

                    // Issue Type / Severity / Priority
                    HStack(spacing: 12) {
                        LabeledMenu(
                            title: "Issue Type",
                            display: vm.issueType,
                            options: [("General","General"),("Safety","Safety"),("Quality","Quality"),("Delay","Delay"),("Other","Other")],
                            onSelectKey: { vm.issueType = $0 }
                        )
                        LabeledMenu(
                            title: "Severity",
                            display: vm.severity,
                            options: [("Minor","Minor"),("Major","Major"),("Critical","Critical")],
                            onSelectKey: { vm.severity = $0 }
                        )
                        LabeledMenu(
                            title: "Priority",
                            display: vm.priority,
                            options: [("Low","Low"),("Medium","Medium"),("High","High"),("Critical","Critical")],
                            onSelectKey: { vm.priority = $0 }
                        )
                    }

                    // Title
                    LabeledTextField(title: "Title", text: $vm.title, placeholder: "Enter a short summary")

                    // Description
                    LabeledTextEditor(title: "Description", text: $vm.description, placeholder: "Describe the issue in detail")

                    // Due Date
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Due Date")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(white: 0.26))
                        DatePicker("", selection: $vm.dueDate, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.timeZone, .current)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.black.opacity(0.08))
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                            )
                    }

                    // Assign Engineers
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Assign Engineers")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(white: 0.26))
                        Menu {
                            ForEach(vm.availableEngineers, id: \.code) { eng in
                                Button(eng.label) { vm.addEngineer(code: eng.code) }
                            }
                        } label: {
                            HStack {
                                Text(vm.availableEngineers.isEmpty ? "No engineers for this property" : "Select Engineer")
                                    .foregroundColor(vm.availableEngineers.isEmpty ? .secondary : Color(white: 0.12))
                                    .font(.system(size: 14))
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .foregroundColor(Color(white: 0.12))
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.black.opacity(0.08))
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                            )
                        }

                        if !vm.assignedEngineerLabels.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(Array(vm.assignedEngineerLabels.enumerated()), id: \.offset) { idx, label in
                                    HStack {
                                        Text(label).font(.system(size: 14)).foregroundColor(Color(white: 0.12))
                                        Spacer()
                                        Button {
                                            vm.removeEngineer(at: idx)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundColor(Color.red)
                                                .font(.system(size: 18))
                                        }
                                    }
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.96)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.06)))
                                }
                            }
                        }
                    }

                    // Reported By (read-only)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Reported By")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(white: 0.26))
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(vm.firstName) \(vm.lastName)")
                                    .font(.system(size: 14))
                                    .foregroundColor(Color(white: 0.12))
                                Text(vm.email)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.black.opacity(0.08))
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                        )
                    }

                    // Attachments (iOS only)
                    #if os(iOS)
                    AttachmentsSection(
                        files: vm.attachmentNames,
                        onPick: { names in vm.attachmentNames = names },
                        onRemove: { idx in vm.attachmentNames.remove(at: idx) }
                    )
                    #endif

                    // Submit
                    Button {
                        Task { await vm.submit() }
                    } label: {
                        Text("Submit Issue")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(vm.isValid ? Color.blue : Color.gray)
                            .cornerRadius(14)
                            .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 4)
                    }
                    .disabled(!vm.isValid || vm.isLoading)
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
        }
        .background(appGroupedBG.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .task { vm.onAppear() }
        .overlay {
            if vm.isLoading {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    ProgressView("Please wait…")
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.15), radius: 20, x: 0, y: 10)
                }
            }
        }
        .alert("Raise Issue", isPresented: $vm.showAlert) {
            Button("OK") {
                if vm.dismissOnOK { dismiss() }
            }
        } message: {
            Text(vm.alertMessage)
        }
    }

    // Cross-platform grouped background
    private var appGroupedBG: Color {
        #if os(iOS)
        return Color(UIColor.systemGroupedBackground)
        #else
        return Color.gray.opacity(0.08)
        #endif
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color(white: 0.23))
                    .padding(6)
            }
            Spacer()
            Text("Raise Issue")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color(white: 0.12))
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "house.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color(white: 0.23))
                    .padding(6)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white)
        .overlay(Rectangle().frame(height: 1).foregroundColor(Color(red: 0.93, green: 0.93, blue: 0.93)), alignment: .bottom)
    }
}

// MARK: - Reusable UI bits

private struct LabeledMenu: View {
    let title: String
    let display: String
    let options: [(String, String)] // (key, label)
    let onSelectKey: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(white: 0.26))
            Menu {
                ForEach(options, id: \.0) { opt in
                    Button(opt.1) { onSelectKey(opt.0) }
                }
                if !display.isEmpty {
                    Divider()
                    Button("Clear Selection") { onSelectKey("") }
                }
            } label: {
                HStack {
                    Text(display.isEmpty ? "Select" : display)
                        .foregroundColor(display.isEmpty ? .secondary : Color(white: 0.12))
                        .font(.system(size: 14))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .foregroundColor(Color(white: 0.12))
                        .font(.system(size: 14, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.black.opacity(0.08))
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                )
            }
        }
    }
}

private struct LabeledTextField: View {
    let title: String
    @Binding var text: String
    var placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(white: 0.26))
            TextField(placeholder, text: $text)
                .font(.system(size: 14))
                .foregroundColor(Color(white: 0.12))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.black.opacity(0.08))
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                )
        }
    }
}

private struct LabeledTextEditor: View {
    let title: String
    @Binding var text: String
    var placeholder: String

    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(white: 0.26))

            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .frame(minHeight: 120)
                    .font(.system(size: 14))
                    .padding(8)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
                    .onTapGesture { isEditing = true }

                if text.isEmpty && !isEditing {
                    Text(placeholder)
                        .foregroundColor(.secondary)
                        .padding(.top, 14)
                        .padding(.leading, 14)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

#if os(iOS)
private struct AttachmentsSection: View {
    let files: [String]
    let onPick: ([String]) -> Void
    let onRemove: (Int) -> Void

    @State private var pickerItems: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Attachments (optional)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(white: 0.26))

            HStack(spacing: 8) {
                PhotosPicker(selection: $pickerItems, matching: .images, photoLibrary: .shared()) {
                    HStack {
                        Image(systemName: "paperclip")
                        Text("Add Photos")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.blue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.black.opacity(0.08))
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    )
                }
                .onChange(of: pickerItems) { _ in
                    Task { await importNames() }
                }
            }

            if !files.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(files.enumerated()), id: \.offset) { idx, name in
                        HStack {
                            Image(systemName: "doc")
                                .foregroundColor(.secondary)
                            Text(name).lineLimit(1)
                            Spacer()
                            Button(role: .destructive) { onRemove(idx) } label: {
                                Image(systemName: "trash")
                            }
                        }
                        .font(.system(size: 14))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.black.opacity(0.06))
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                        )
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func importNames() async {
        var names: [String] = []
        for item in pickerItems {
            if let data = try? await item.loadTransferable(type: Data.self) {
                // Best-effort derive a filename; in real app you’d upload data
                let derived = "photo_\(abs(data.hashValue)).jpg"
                names.append(derived)
            } else {
                names.append("photo.jpg")
            }
        }
        onPick(files + names)
        pickerItems = []
    }
}
#endif

// MARK: - Preview

#if DEBUG
struct RaiseIssueView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            RaiseIssueView(
                firstName: "Jaswanth",
                lastName: "S",
                email: "jaswanth@example.com",
                employeeCode: "EMP_CON_003"
            )
        }
    }
}
#endif
