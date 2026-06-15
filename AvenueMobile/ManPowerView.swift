// ManPowerView.swift
// SwiftUI port of your React Native ManPower screen
// iOS 16+ (also compiles on macOS with keyboard no-ops)

import SwiftUI
import Combine

// MARK: - Models

struct Contractor: Identifiable, Codable, Hashable {
    var id: String { contractor_id }
    let contractor_id: String
    let contractor_name: String

    enum CodingKeys: String, CodingKey {
        case contractor_id, contractor_name
    }

    init(contractor_id: String, contractor_name: String) {
        self.contractor_id = contractor_id
        self.contractor_name = contractor_name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        // Accept Int or String for contractor_id
        if let intId = try? c.decode(Int.self, forKey: .contractor_id) {
            self.contractor_id = String(intId)
        } else if let strId = try? c.decode(String.self, forKey: .contractor_id) {
            self.contractor_id = strId
        } else {
            self.contractor_id = ""
        }

        self.contractor_name = (try? c.decode(String.self, forKey: .contractor_name)) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contractor_id, forKey: .contractor_id)
        try c.encode(contractor_name, forKey: .contractor_name)
    }
}

struct Labour: Identifiable, Codable, Hashable {
    // British spelling to match usages
    var id: String { labour_id }
    let labour_id: String
    let labour_name: String

    // Accept both labor_* and labour_* from API, and Int/String ids
    enum CodingKeys: String, CodingKey {
        case labour_id = "labour_id"
        case labour_name = "labour_name"
        case labor_id = "labor_id"
        case labor_name = "labor_name"
    }

    init(labour_id: String, labour_name: String) {
        self.labour_id = labour_id
        self.labour_name = labour_name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        // ID can be under labour_id/labor_id and as Int or String
        if let strId = try? c.decode(String.self, forKey: .labour_id) {
            self.labour_id = strId
        } else if let strId = try? c.decode(String.self, forKey: .labor_id) {
            self.labour_id = strId
        } else if let intId = try? c.decode(Int.self, forKey: .labour_id) {
            self.labour_id = String(intId)
        } else if let intId = try? c.decode(Int.self, forKey: .labor_id) {
            self.labour_id = String(intId)
        } else {
            self.labour_id = ""
        }

        // Name can be under labour_name/labor_name (usually String)
        if let name = try? c.decode(String.self, forKey: .labour_name) {
            self.labour_name = name
        } else if let name = try? c.decode(String.self, forKey: .labor_name) {
            self.labour_name = name
        } else {
            self.labour_name = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(labour_id, forKey: .labour_id)
        try c.encode(labour_name, forKey: .labour_name)
    }
}

struct WorkType: Identifiable, Codable, Hashable {
    var id: String { work_type_id }
    let work_type_id: String
    let work_type_name: String
}

// ProjectOption is defined elsewhere in your project (MasterItemsView.swift)
// struct ProjectOption { let key: String; let label: String }

struct DailyWorkPayload: Codable {
    let project_id: String
    let property_id: String
    let engineer_id: String

    let contractor_id: String?
    let contractor_name: String?
    let labour_id: String?
    let labour_name: String?

    let date: String?

    let hours_worked: Int?
    let contractor_type: String
    let remarks: String?
    let work_duration_type: String?
    let day_type: String?

    let num_workers: Int?

    let work_completed_sqft: Double?
    let work_completed_cubic_meter: Double?
    let unit_type: String
    let entry_type: String

    let skilled_count: Int?
    let unskilled_count: Int?
}

// MARK: - ViewModel

@MainActor
final class ManPowerVM: ObservableObject {
    // Input (init):
    let engineerCode: String

    // Form state (labels for display, ids for submission)
    @Published var project: String = "Select Project"
    @Published var projectId: String? = nil
    @Published var property: String = "Select Property"
    @Published var propertyId: String? = nil

    @Published var contractorOrLabour: String = "Contractor" // Contractor | Labour

    // Contractor fields
    @Published var contractorName: String = ""
    @Published var contractorId: String = ""
    @Published var contractorType: String = "Contractor" // Contractor | NMR
    @Published var skilledCount: String = ""
    @Published var unskilledCount: String = ""
    @Published var numWorkers: String = "" // derived for Contractor, editable for Labour

    // Labour fields
    @Published var labourName: String = ""
    @Published var labourId: String = ""

    // Duration
    @Published var workDurationType: String = "hourly" // hourly | daily
    @Published var dayType: String = ""                // half | full or ""
    @Published var numHours: String = ""

    // Units / entry
    @Published var unitType: String = "sqft" // sqft | cubic
    @Published var sqUnit: String = "0"
    @Published var entryType: String = "Regular" // Regular | Add On

    // Common
    @Published var remarks: String = ""
    @Published var currentWeekDates: [Date] = []
    @Published var selectedDate: Date? = nil

    // Data sets
    @Published var contractors: [Contractor] = []
    @Published var labours: [Labour] = []
    @Published var workTypes: [WorkType] = []
    @Published var workerType: String = "" // preserved for parity

    // Options for project/property pickers
    @Published var projectOptions: [ProjectOption] = []
    @Published var propertyOptions: [ProjectOption] = []

    // Dialog / navigation
    @Published var showDialog = false
    @Published var dialogMessage = ""
    @Published var isSuccess = false

    init(engineerCode: String) {
        self.engineerCode = engineerCode
    }

    // MARK: Lifecycle

    func onAppear() {
        calculateCurrentWeekDates()
        Task {
            await fetchWorkTypes()
            await fetchAssignedProjects(for: engineerCode)
        }
    }

    // MARK: Fetchers

    func fetchAssignedProjects(for employeeCode: String) async {
        guard let url = URL(string: "https://prod.datso.io/employee-project/\(employeeCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? employeeCode)") else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 500 < 300 else {
                show("Failed to fetch your assigned projects."); return
            }
            let raw = try JSONSerialization.jsonObject(with: data) as? Any
            var list: [[String: Any]] = []
            if let arr = raw as? [[String: Any]] {
                list = arr
            } else if let obj = raw as? [String: Any], let arr = obj["projects"] as? [[String: Any]] {
                list = arr
            }
            let options: [ProjectOption] = list.compactMap { p in
                let key = String(describing: p["project_id"] ?? p["projectId"] ?? p["id"] ?? "")
                let label = String(describing: p["project_name"] ?? p["projectName"] ?? p["name"] ?? "")
                guard !key.isEmpty, !label.isEmpty else { return nil }
                return ProjectOption(key: key, label: label)
            }
            self.projectOptions = options

            if options.isEmpty {
                self.project = "Select Project"
                self.projectId = nil
                self.propertyOptions = []
                self.property = "Select Property"
                self.propertyId = nil
                show("No projects assigned to you. Please contact your admin.")
            } else if options.count == 1 {
                handleProjectSelect(options[0])
            }
        } catch {
            show("Failed to fetch your assigned projects.")
            self.projectOptions = []
        }
    }

    func fetchAssignedProperties(projectId: String, employeeCode: String) async {
        guard let url = URL(string: "https://prod.datso.io/employee-properties/\(projectId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? projectId)/\(employeeCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? employeeCode)") else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 500 < 300 else {
                show("Failed to fetch your assigned properties."); return
            }
            let raw = try JSONSerialization.jsonObject(with: data) as? Any
            var list: [[String: Any]] = []
            if let arr = raw as? [[String: Any]] {
                list = arr
            } else if let obj = raw as? [String: Any], let arr = obj["properties"] as? [[String: Any]] {
                list = arr
            }
            let options: [ProjectOption] = list.compactMap { p in
                let key = String(describing: p["propertyid"] ?? p["property_id"] ?? p["id"] ?? "")
                let label = String(describing: p["name"] ?? p["property_name"] ?? p["title"] ?? "Unnamed Property")
                guard !key.isEmpty, !label.isEmpty else { return nil }
                return ProjectOption(key: key, label: label)
            }
            self.propertyOptions = options

            if options.isEmpty {
                self.property = "Select Property"
                self.propertyId = nil
                show("No properties assigned for this project. Please contact your admin.")
            } else if options.count == 1 {
                self.property = options[0].label
                self.propertyId = options[0].key
            }
        } catch {
            show("Failed to fetch your assigned properties.")
            self.propertyOptions = []
        }
    }

    func fetchContractors() async {
        guard let pid = projectId, let propId = propertyId,
              var comps = URLComponents(string: "https://prod.datso.io/manpower/assigned-contractors") else { return }
        comps.queryItems = [
            URLQueryItem(name: "project_id", value: pid),
            URLQueryItem(name: "property_id", value: propId)
        ]
        guard let url = comps.url else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 500 < 300 else {
                show("Failed to fetch assigned contractors"); return
            }
            // Endpoint returns a raw array; Contractor now accepts Int or String IDs
            let decoded = try JSONDecoder().decode([Contractor].self, from: data)
            self.contractors = decoded
            if let first = decoded.first {
                contractorName = first.contractor_name
                contractorId = first.contractor_id
            } else {
                contractorName = ""
                contractorId = ""
            }
        } catch {
            show("Failed to fetch assigned contractors")
            self.contractors = []
            self.contractorName = ""
            self.contractorId = ""
        }
    }

    func fetchLabours() async {
        guard let pid = projectId, let propId = propertyId,
              var comps = URLComponents(string: "https://prod.datso.io/manpower/assigned-labors") else { return }
        comps.queryItems = [
            URLQueryItem(name: "project_id", value: pid),
            URLQueryItem(name: "property_id", value: propId)
        ]
        guard let url = comps.url else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 500 < 300 else {
                show("Failed to fetch assigned labors"); return
            }
            let decoded = try JSONDecoder().decode([Labour].self, from: data)
            // De-dupe by name
            var unique: [Labour] = []
            for l in decoded {
                if !unique.contains(where: { $0.labour_name == l.labour_name }) {
                    unique.append(l)
                }
            }
            self.labours = unique
            if let first = unique.first {
                labourName = first.labour_name
                labourId = first.labour_id
            } else {
                labourName = ""
                labourId = ""
            }
        } catch {
            show("Failed to fetch assigned labors")
            self.labours = []
            self.labourName = ""
            self.labourId = ""
        }
    }

    func fetchWorkTypes() async {
        guard let url = URL(string: "https://prod.datso.io/work-types") else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 500 < 300 else {
                show("Failed to fetch work types"); return
            }
            // Try envelope, else raw array of objects
            if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = raw["work_types"] as? [[String: Any]] {
                let types: [WorkType] = arr.compactMap { dict in
                    guard let wid = dict["work_type_id"] as? String ?? (dict["work_type_id"] as? Int).map(String.init),
                          let wname = dict["work_type_name"] as? String else { return nil }
                    return WorkType(work_type_id: wid, work_type_name: wname)
                }
                self.workTypes = types
            } else {
                // fallback to decode directly
                self.workTypes = (try? JSONDecoder().decode([WorkType].self, from: data)) ?? []
            }
            if let first = self.workTypes.first { self.workerType = first.work_type_name }
        } catch {
            show("Failed to fetch work types")
            self.workTypes = []
        }
    }

    // MARK: Handlers

    func handleProjectSelect(_ option: ProjectOption) {
        projectId = option.key
        property = "Select Property"
        propertyId = nil
        propertyOptions = []
        Task { await fetchAssignedProperties(projectId: option.key, employeeCode: engineerCode) }
    }

    func handlePropertySelect(_ option: ProjectOption) {
        propertyId = option.key
        Task {
            await fetchContractors()
            await fetchLabours()
        }
    }

    func handleContractorOrLabourChange(_ v: String) {
        contractorOrLabour = v
        if v == "Contractor" {
            updateDerivedWorkers()
        }
    }

    func updateDerivedWorkers() {
        if contractorOrLabour == "Contractor" {
            let s = Int(skilledCount) ?? 0
            let u = Int(unskilledCount) ?? 0
            let total = s + u
            numWorkers = total > 0 ? String(total) : ""
        }
    }

    func handleWorkDurationChange(_ key: String) {
        workDurationType = key
        if key == "hourly" {
            dayType = ""
        } else {
            numHours = ""
        }
    }

    func submit() async {
        guard let pid = projectId, project != "Select Project" else {
            show("Please select a project before submitting."); return
        }
        guard let propId = propertyId, property != "Select Property" else {
            show("Please select a property before submitting."); return
        }

        let dateStr: String? = {
            guard let d = selectedDate else { return nil }
            let f = DateFormatter()
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = .current
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: d)
        }()

        let isContractor = contractorOrLabour == "Contractor"
        let hoursWorked = (contractorType == "NMR") ? nil : (Int(numHours) ?? 0 == 0 ? nil : Int(numHours))
        let remarksVal: String? = (contractorType == "NMR") ? nil : (remarks.isEmpty ? nil : remarks)
        let durationType: String? = (contractorType == "NMR") ? nil : workDurationType
        let dayTypeVal: String? = (contractorType == "NMR") ? nil : (workDurationType == "daily" ? (dayType.isEmpty ? nil : dayType) : nil)

        let totalWorkers: Int? = {
            let n = Int(numWorkers) ?? 0
            return n == 0 ? nil : n
        }()

        let sqft: Double? = unitType == "sqft" ? (Double(sqUnit) ?? 0) : nil
        let cubic: Double? = unitType == "cubic" ? (Double(sqUnit) ?? 0) : nil

        let skilled = isContractor ? (Int(skilledCount) ?? 0) : nil
        let unskilled = isContractor ? (Int(unskilledCount) ?? 0) : nil

        let payload = DailyWorkPayload(
            project_id: pid,
            property_id: propId,
            engineer_id: engineerCode,
            contractor_id: isContractor ? (contractorId.isEmpty ? nil : contractorId) : nil,
            contractor_name: isContractor ? (contractorName.isEmpty ? nil : contractorName) : nil,
            labour_id: isContractor ? nil : (labourId.isEmpty ? nil : labourId),
            labour_name: isContractor ? nil : (labourName.isEmpty ? nil : labourName),
            date: dateStr,
            hours_worked: hoursWorked,
            contractor_type: isContractor ? contractorType : "",
            remarks: remarksVal,
            work_duration_type: durationType,
            day_type: dayTypeVal,
            num_workers: totalWorkers,
            work_completed_sqft: sqft == 0 ? nil : sqft,
            work_completed_cubic_meter: cubic == 0 ? nil : cubic,
            unit_type: unitType,
            entry_type: entryType,
            skilled_count: skilled == 0 ? nil : skilled,
            unskilled_count: unskilled == 0 ? nil : unskilled
        )

        guard let url = URL(string: "https://prod.datso.io/daily-work") else { return }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(payload)

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                show("An error occurred while submitting the data."); return
            }
            if (200..<300).contains(http.statusCode) {
                self.isSuccess = true
                show("\(isContractor ? "Contractor" : "Labour") work details saved!")
                resetFields()
            } else {
                // optional: print(String(data: data, encoding: .utf8) ?? "")
                self.isSuccess = false
                show("Failed to save daily work details.")
            }
        } catch {
            show("An error occurred while submitting the data.")
        }
    }

    func resetFields() {
        project = "Select Project"
        projectId = nil
        property = "Select Property"
        propertyId = nil

        contractorOrLabour = "Contractor"
        contractorName = contractors.first?.contractor_name ?? ""
        contractorId = contractors.first?.contractor_id ?? ""

        labourName = labours.first?.labour_name ?? ""
        labourId = labours.first?.labour_id ?? ""

        contractorType = "Contractor"
        workDurationType = "hourly"
        dayType = ""
        workerType = workTypes.first?.work_type_name ?? ""
        unitType = "sqft"

        numHours = ""
        numWorkers = ""
        sqUnit = ""
        skilledCount = ""
        unskilledCount = ""
        remarks = ""

        propertyOptions = []
        contractors = []
        labours = []

        selectedDate = currentWeekDates.first

        Task { await fetchAssignedProjects(for: engineerCode) }
    }

    // MARK: Utils

    func calculateCurrentWeekDates() {
        var cal = Calendar.current
        cal.firstWeekday = 1 // Sunday
        let now = Date()
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        let weekStart = cal.date(from: comps) ?? now
        var dates: [Date] = []
        for i in 0..<7 {
            if let d = cal.date(byAdding: .day, value: i, to: weekStart) {
                dates.append(d)
            }
        }
        currentWeekDates = dates
        selectedDate = dates.first
    }

    func formatDate(_ d: Date?) -> String {
        guard let d else { return "Select a Date" }
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .none
        return f.string(from: d)
    }

    private func show(_ msg: String) {
        dialogMessage = msg
        showDialog = true
    }
}

// MARK: - View

struct ManPowerView: View {
    @StateObject private var vm: ManPowerVM
    @Environment(\.dismiss) private var dismiss

    init(engineerCode: String) {
        _vm = StateObject(wrappedValue: ManPowerVM(engineerCode: engineerCode))
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView {
                VStack(spacing: 16) {
                    // Project & Property
                    Group {
                        LabeledMenuPicker(
                            title: "Project",
                            selectionKey: Binding(
                                get: { vm.projectId ?? "" },
                                set: { newKey in
                                    vm.projectId = newKey.isEmpty ? nil : newKey
                                    if let opt = vm.projectOptions.first(where: { $0.key == newKey }) {
                                        vm.handleProjectSelect(opt)
                                    } else {
                                        vm.project = "Select Project"
                                        vm.property = "Select Property"
                                        vm.propertyId = nil
                                    }
                                }),
                            display: vm.project,
                            options: vm.projectOptions.map { ($0.key, $0.label) }
                        )

                        LabeledMenuPicker(
                            title: "Property",
                            selectionKey: Binding(
                                get: { vm.propertyId ?? "" },
                                set: { newKey in
                                    vm.propertyId = newKey.isEmpty ? nil : newKey
                                    if let opt = vm.propertyOptions.first(where: { $0.key == newKey }) {
                                        vm.handlePropertySelect(opt)
                                    } else {
                                        vm.property = "Select Property"
                                    }
                                }),
                            display: vm.property,
                            options: vm.propertyOptions.map { ($0.key, $0.label) }
                        )
                    }

                    // Role
                    LabeledMenuPicker(
                        title: "Entry For",
                        selectionKey: Binding(
                            get: { vm.contractorOrLabour },
                            set: { vm.handleContractorOrLabourChange($0) }),
                        display: vm.contractorOrLabour,
                        options: [("Contractor", "Contractor"), ("Labour", "Labour")]
                    )

                    // Contractor-specific
                    if vm.contractorOrLabour == "Contractor" {
                        LabeledMenuPicker(
                            title: "Contractor Name",
                            selectionKey: Binding(
                                get: { vm.contractorId },
                                set: { newId in
                                    vm.contractorId = newId
                                    if let c = vm.contractors.first(where: { $0.contractor_id == newId }) {
                                        vm.contractorName = c.contractor_name
                                    } else {
                                        vm.contractorName = ""
                                    }
                                }),
                            display: vm.contractorName.isEmpty ? "NO DATA" : vm.contractorName,
                            options: vm.contractors.map { ($0.contractor_id, $0.contractor_name) },
                            disabled: vm.contractors.isEmpty
                        )
                        LabeledMenuPicker(
                            title: "Contractor Type",
                            selectionKey: $vm.contractorType,
                            display: vm.contractorType,
                            options: [("Contractor", "Contractor"), ("NMR", "NMR")]
                        )

                        FloatingTextField(title: "Skilled Workers",
                                          text: $vm.skilledCount,
                                          keyboard: .numberPad,
                                          onChange: { vm.updateDerivedWorkers() })

                        FloatingTextField(title: "Unskilled Workers",
                                          text: $vm.unskilledCount,
                                          keyboard: .numberPad,
                                          onChange: { vm.updateDerivedWorkers() })

                        LabeledMenuPicker(
                            title: "Work Duration Type",
                            selectionKey: Binding(
                                get: { vm.workDurationType },
                                set: { vm.handleWorkDurationChange($0) }),
                            display: vm.workDurationType.capitalized,
                            options: [("hourly", "Hourly"), ("daily", "Daily")]
                        )

                        if vm.workDurationType == "daily" {
                            LabeledMenuPicker(
                                title: "Day Type",
                                selectionKey: $vm.dayType,
                                display: vm.dayType.isEmpty ? "Select" : (vm.dayType == "half" ? "Half Day" : "Full Day"),
                                options: [("half", "Half Day"), ("full", "Full Day")]
                            )
                        }

                        if vm.workDurationType == "hourly" {
                            FloatingTextField(title: "Number of Hours",
                                              text: $vm.numHours,
                                              keyboard: .numberPad)
                        }

                        FloatingTextField(title: "Number of Workers",
                                          text: $vm.numWorkers,
                                          keyboard: .numberPad,
                                          disabled: true)

                        if vm.contractorType == "Contractor" {
                            LabeledMenuPicker(
                                title: "Unit Type",
                                selectionKey: $vm.unitType,
                                display: vm.unitType == "sqft" ? "Square Feet (SQFT)" : "Cubic Meter (m³)",
                                options: [("sqft", "Square Feet (SQFT)"), ("cubic", "Cubic Meter (m³)")]
                            )
                            FloatingTextField(title: vm.unitType == "sqft" ? "Number of SQFT" : "Number of Cubic Meters",
                                              text: $vm.sqUnit,
                                              keyboard: .decimalPad)
                        }
                    }

                    // Labour-specific
                    if vm.contractorOrLabour == "Labour" {
                        LabeledMenuPicker(
                            title: "Labour Name",
                            selectionKey: Binding(
                                get: { vm.labourId },
                                set: { newId in
                                    vm.labourId = newId
                                    if let l = vm.labours.first(where: { $0.labour_id == newId }) {
                                        vm.labourName = l.labour_name
                                    } else {
                                        vm.labourName = ""
                                    }
                                }),
                            display: vm.labourName.isEmpty ? "NO DATA" : vm.labourName,
                            options: vm.labours.map { ($0.labour_id, $0.labour_name) },
                            disabled: vm.labours.isEmpty
                        )

                        LabeledMenuPicker(
                            title: "Work Duration Type",
                            selectionKey: Binding(
                                get: { vm.workDurationType },
                                set: { vm.handleWorkDurationChange($0) }),
                            display: vm.workDurationType.capitalized,
                            options: [("hourly", "Hourly"), ("daily", "Daily")]
                        )

                        if vm.workDurationType == "daily" {
                            LabeledMenuPicker(
                                title: "Day Type",
                                selectionKey: $vm.dayType,
                                display: vm.dayType.isEmpty ? "Select" : (vm.dayType == "half" ? "Half Day" : "Full Day"),
                                options: [("half", "Half Day"), ("full", "Full Day")]
                            )
                        }

                        if vm.workDurationType == "hourly" {
                            FloatingTextField(title: "Number of Hours",
                                              text: $vm.numHours,
                                              keyboard: .numberPad)
                        }

                        FloatingTextField(title: "Number of Workers",
                                          text: $vm.numWorkers,
                                          keyboard: .numberPad)
                    }

                    // Common fields
                    LabeledMenuPicker(
                        title: "Date",
                        selectionKey: Binding(
                            get: {
                                if let d = vm.selectedDate, let idx = vm.currentWeekDates.firstIndex(of: d) {
                                    return String(idx)
                                }
                                return ""
                            },
                            set: { newKey in
                                if let idx = Int(newKey), idx < vm.currentWeekDates.count {
                                    vm.selectedDate = vm.currentWeekDates[idx]
                                }
                            }),
                        display: vm.formatDate(vm.selectedDate),
                        options: vm.currentWeekDates.enumerated().map { (idx, d) in (String(idx), vm.formatDate(d)) }
                    )

                    LabeledMenuPicker(
                        title: "Type",
                        selectionKey: $vm.entryType,
                        display: vm.entryType,
                        options: [("Regular", "Regular"), ("Add On", "Add On")]
                    )

                    FloatingTextField(title: "Remarks",
                                      text: $vm.remarks,
                                      keyboard: .default)
                        .padding(.bottom, 4)

                    Button {
                        Task { await vm.submit() }
                    } label: {
                        Text("Submit")
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(hexCode: "#2563EB"))
                            .cornerRadius(14)
                            .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .background(Color.white)
        .task { vm.onAppear() }
        .alert("Message", isPresented: $vm.showDialog) {
            Button("OK") {
                if vm.isSuccess {
                    dismiss()
                }
            }
            if vm.isSuccess {
                Button("Add Another") {
                    vm.showDialog = false
                    vm.resetFields()
                }
            }
        } message: { Text(vm.dialogMessage) }
    }

    // MARK: Header

    private var headerBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .foregroundColor(Color(hexCode: "#5a5a5c"))
                    .font(.system(size: 18, weight: .semibold))
            }
            Text("Man Power")
                .font(.system(size: 20, weight: .heavy))
                .foregroundColor(Color(hexCode: "#111827"))
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "house.fill")
                    .foregroundColor(Color(hexCode: "#5a5a5c"))
                    .font(.system(size: 18, weight: .semibold))
            }
        }
        .padding(16)
        .background(
            Color.white
                .overlay(Rectangle().frame(height: 0.5).foregroundColor(Color(hexCode: "#E5E7EB")), alignment: .bottom)
        )
    }
}

// MARK: - Reusable Components

private struct LabeledMenuPicker: View {
    let title: String
    @Binding var selectionKey: String
    let display: String
    let options: [(String, String)] // (key, label)
    var disabled: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(hexCode: "#374151"))
            Menu {
                ForEach(options, id: \.0) { opt in
                    Button(opt.1) { selectionKey = opt.0 }
                }
                if !selectionKey.isEmpty {
                    Divider()
                    Button("Clear Selection") { selectionKey = "" }
                }
            } label: {
                HStack {
                    Text(display)
                        .foregroundColor(Color(hexCode: "#111827")) // keep black/dynamic
                        .font(.system(size: 14))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .foregroundColor(Color(hexCode: "#111827"))
                        .font(.system(size: 14, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(hexCode: "#D1D5DB"))
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hexCode: "#FAFAFA")))
                )
                .tint(.primary) // prevent blue tint on iOS
            }
            .disabled(disabled)
            .opacity(disabled ? 0.6 : 1.0)
        }
    }
}

private struct FloatingTextField: View {
    let title: String
    @Binding var text: String
    var keyboard: PlatformKeyboardType = .default
    var disabled: Bool = false
    var onChange: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(hexCode: "#374151"))
            TextField("", text: $text)
                #if os(iOS)
                .keyboardType(keyboard)
                #endif
                .disabled(disabled)
                .font(.system(size: 14))
                .foregroundColor(Color(hexCode: "#111827"))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(hexCode: "#D1D5DB"))
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hexCode: "#FAFAFA")))
                )
                .onChange(of: text) { _ in onChange?() }
        }
    }
}

// MARK: - Cross-platform keyboard helper

#if os(iOS)
typealias PlatformKeyboardType = UIKeyboardType
#else
enum PlatformKeyboardType {
    case `default`, numberPad, decimalPad
}
#endif

// MARK: - Helpers

fileprivate extension Color {
    init(hexCode: String) {
        let hex = hexCode.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 8: (a,r,g,b) = ((int & 0xff000000) >> 24, (int & 0x00ff0000) >> 16, (int & 0x0000ff00) >> 8, int & 0x000000ff)
        case 6: (a,r,g,b) = (255,(int & 0xff0000) >> 16,(int & 0x00ff00) >> 8,int & 0x0000ff)
        default:(a,r,g,b) = (255,0,0,0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
}

// MARK: - Preview

struct ManPowerView_Previews: PreviewProvider {
    static var previews: some View {
        ManPowerView(engineerCode: "EMP001")
    }
}
