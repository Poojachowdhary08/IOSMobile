import SwiftUI
import Network
import Combine

#if os(iOS)
import UIKit
#endif

// MARK: - Telemetry Bridge

enum TelemetryBridge {
    static func trackScreen(_ name: String, extra: [String: Any] = [:]) {}
    static func startScreenTimer(_ name: String, extra: [String: Any] = [:]) -> (() -> Void)? { { } }
    static func trackUI(screen: String, element: String, action: String, extra: [String: Any] = [:]) {}
    static func trackNetwork(url: String, method: String, status: Int, durationMs: Int, ok: Bool, extra: [String: Any] = [:]) {}
    static func updateDynamicContext(_ extra: [String: Any] = [:]) {}
    static func clearDynamicContext() {}
    static func flushTelemetry(reason: String) async {}
}

// MARK: - Helpers

private func safeJSONStringToDict(_ json: String?) -> [String: Any]? {
    guard let json, let data = json.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

private func observedPlural(_ n: Int) -> String { n == 1 ? "" : "s" }

private func toLocalYMD(_ d: Date) -> String {
    let cal = Calendar.current
    let comps = cal.dateComponents([.year, .month, .day], from: d)
    let y = comps.year ?? 0
    let m = String(comps.month ?? 0).padStart(2, with: "0")
    let day = String(comps.day ?? 0).padStart(2, with: "0")
    return "\(y)-\(m)-\(day)"
}

private extension String {
    func padStart(_ len: Int, with char: Character) -> String {
        if count >= len { return self }
        return String(repeating: String(char), count: len - count) + self
    }
}

private func isNonNegativeNumber(_ v: String) -> Bool {
    guard let n = Double(v) else { return false }
    return n >= 0
}

private func formatDDMMYYYY(_ date: Date?) -> String {
    guard let date else { return "Select a Date" }
    let df = DateFormatter()
    df.dateFormat = "dd-MM-yyyy"
    return df.string(from: date)
}

// MARK: - API / Constants

private let API_BASE =
    ProcessInfo.processInfo.environment["EXPO_PUBLIC_API_BASE"] ??
    ProcessInfo.processInfo.environment["REACT_APP_API_BASE"] ??
    "https://test.datso.io"

private let TTL_MS: TimeInterval = 7 * 24 * 60 * 60
private let OUTBOX_KEY = "outbox:daily-work:v1"
private let MAX_RETRIES = 8
private let BACKOFF_BASE_MS: Double = 10_000

// MARK: - Models

struct ContractorDTO: Codable, Hashable, Identifiable {
    let contractor_id: String
    let contractor_name: String
    var id: String { contractor_id }
}

struct LabourDTO: Codable, Hashable, Identifiable {
    let labor_id: String
    let labor_name: String
    var id: String { labor_id }
}

struct WorkTypeDTO: Codable, Hashable, Identifiable {
    let work_type_id: String
    let work_type_name: String
    var id: String { work_type_id }
}

struct PhaseDTO: Codable, Hashable, Identifiable {
    let phase_id: String
    let phase_name: String
    let status: String?
    var id: String { phase_id }
}

enum PersonType: String, CaseIterable, Identifiable {
    case contractor = "Contractor"
    case labour = "Labour"
    var id: String { rawValue }
}

enum ContractorType: String, CaseIterable, Identifiable {
    case contractor = "Contractor"
    case nmr = "NMR"
    var id: String { rawValue }
}

enum WorkDuration: String, CaseIterable, Identifiable {
    case hourly
    case daily
    var id: String { rawValue }
}

enum EntryType: String, CaseIterable, Identifiable {
    case regular = "Regular"
    case customerAddOn = "Customer Add On"
    case avenueAddOn = "Avenue Add On"
    var id: String { rawValue }
}

enum DayType: String, CaseIterable, Identifiable {
    case none = ""
    case half
    case full
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Select"
        case .half: return "Half Day"
        case .full: return "Full Day"
        }
    }
}

enum UnitType: String, CaseIterable, Identifiable, Codable {
    case sqft
    case rft
    case cubic
    case auger12 = "auger_12"
    case auger15 = "auger_15"
    case auger18 = "auger_18"
    case cbft

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sqft:    return "Square Feet (SQFT)"
        case .rft:     return "Running Feet (RFT)"
        case .cubic:   return "Cubic Meter (m³)"
        case .auger12: return "12 Augurs"
        case .auger15: return "15 Augurs"
        case .auger18: return "18 Augurs"
        case .cbft:    return "Cubic Feet (CBFT)"
        }
    }
}

struct UnitEntry: Identifiable, Codable, Hashable {
    var id: String
    var unit_type: UnitType
    var quantity: String
    var skilled_count: String
    var unskilled_count: String

    static func make(_ unit: UnitType = .sqft) -> UnitEntry {
        UnitEntry(id: "\(Date().timeIntervalSince1970)_\(UUID().uuidString)",
                  unit_type: unit, quantity: "0", skilled_count: "", unskilled_count: "")
    }
}

struct CacheEnvelope<T: Codable>: Codable {
    let ts: TimeInterval
    let data: T
}

struct LabourOutboxItem: Codable, Identifiable, Hashable {
    let id: String
    let url: String
    let method: String
    let headers: [String: String]
    let body: LabourDailyWorkPayload
    let createdAt: TimeInterval
    var attempts: Int
    var nextAttemptAt: TimeInterval
}

struct LabourDailyWorkPayload: Codable, Hashable {
    let project_id: String
    let property_id: String
    let engineer_id: String
    let engineer_name: String?
    let contractor_id: String?
    let contractor_name: String?
    let labour_id: String?
    let labour_name: String?
    let date: String?
    let hours_worked: Double
    let contractor_type: String
    let remarks: String?
    let work_duration_type: String?
    let day_type: String?
    let num_workers: Int
    let entry_type: String
    let skilled_count: Int
    let unskilled_count: Int
    let phase_id: String
    let phase_name: String
    let unit_type: String
    let work_completed_sqft: Double
    let work_completed_cubic_meter: Double
}

// MARK: - Network Monitor

@MainActor
final class LabourFormNetworkMonitor: ObservableObject {
    @Published var isConnected: Bool? = nil
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "labour.form.network.monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.isConnected = path.status == .satisfied }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}

// MARK: - ViewModel

@MainActor
final class LabourDetailsFormViewModel: ObservableObject {
    let projectID: String
    let propertyID: String
    let engineerCode: String
    let engineerName: String
    let userDetailsJSON: String?

    @Published var contractorOrLabour: PersonType = .contractor
    @Published var contractorName = ""
    @Published var labourName = ""
    @Published var workerType = ""
    @Published var remarks = ""
    @Published var numHours = "0"
    @Published var sqUnit = "0"
    @Published var numWorkers = ""
    @Published var currentWeekDates: [Date] = []
    @Published var selectedDate: Date? = nil
    @Published var contractors: [ContractorDTO] = []
    @Published var labors: [LabourDTO] = []
    @Published var workTypes: [WorkTypeDTO] = []
    @Published var phases: [PhaseDTO] = []
    @Published var phaseId = ""
    @Published var phaseName = ""
    @Published var contractorId = ""
    @Published var labourId = ""
    @Published var workDurationType: WorkDuration = .hourly
    @Published var dayType: DayType = .none
    @Published var contractorType: ContractorType = .contractor
    @Published var unitType: UnitType = .sqft
    @Published var entryType: EntryType = .regular
    @Published var skilledCount = ""
    @Published var unskilledCount = ""
    @Published var unitEntries: [UnitEntry] = [.make(.sqft)]
    @Published var dialogVisible = false
    @Published var dialogMessage = ""
    @Published var isSuccess = false
    @Published var pendingCount = 0
    @Published var isConnected: Bool? = nil
    @Published var isLoading = false

    private var outboxSendingLock = false

    init(projectID: String, propertyID: String, userDetailsJSON: String?) {
        self.projectID      = projectID
        self.propertyID     = propertyID
        self.userDetailsJSON = userDetailsJSON
        let dict = safeJSONStringToDict(userDetailsJSON)
        self.engineerCode = (dict?["employee_code"] as? String) ?? ""
        self.engineerName =
            (dict?["employee_name"] as? String) ??
            (dict?["name"] as? String) ??
            (dict?["full_name"] as? String) ?? ""
    }

    var showOfflineBanner: Bool {
        isConnected == false && (!contractors.isEmpty || !labors.isEmpty || !workTypes.isEmpty)
    }

    var needsUnitTable: Bool {
        contractorOrLabour == .contractor && contractorType == .contractor
    }

    var tableTotals: (skilled: Int, unskilled: Int, total: Int) {
        let skilled   = unitEntries.reduce(0) { $0 + (Int($1.skilled_count)   ?? 0) }
        let unskilled = unitEntries.reduce(0) { $0 + (Int($1.unskilled_count) ?? 0) }
        return (skilled, unskilled, skilled + unskilled)
    }

    var totalWorkers: Int {
        if needsUnitTable { return tableTotals.total }
        return (Int(skilledCount) ?? 0) + (Int(unskilledCount) ?? 0)
    }

    private func cacheKeyContractors() -> String { "cache:manpower:assigned-contractors:v1:\(projectID):\(propertyID)" }
    private func cacheKeyLabours()     -> String { "cache:manpower:assigned-labours:v1:\(projectID):\(propertyID)" }
    private func cacheKeyWorkTypes()   -> String { "cache:work-types:v1" }
    private func cacheKeyPhases()      -> String { "cache:phases:in-progress:v1:\(propertyID)" }

    func onAppear() async {
        TelemetryBridge.updateDynamicContext(["screen": "LabourDetailsFormScreen", "engineerCode": engineerCode, "projectID": projectID, "propertyID": propertyID])
        TelemetryBridge.trackScreen("LabourDetailsFormScreen", extra: ["engineerCode": engineerCode, "projectID": projectID, "propertyID": propertyID])
        calculateCurrentWeekDates()
        await updatePendingCount()
        await fetchContractors()
        await fetchLabors()
        await fetchWorkTypes()
        await fetchPhases()
        tryProcessOutbox(reason: "startup_flush")
    }

    func onDisappear() async {
        TelemetryBridge.clearDynamicContext()
        await TelemetryBridge.flushTelemetry(reason: "screen_unmount")
    }

    func setConnectivity(_ connected: Bool?) {
        self.isConnected = connected
        if connected == true { tryProcessOutbox(reason: "netinfo_connected") }
    }

    private func saveCache<T: Codable>(_ key: String, _ data: T) async {
        let env = CacheEnvelope(ts: Date().timeIntervalSince1970, data: data)
        if let encoded = try? JSONEncoder().encode(env) { UserDefaults.standard.set(encoded, forKey: key) }
    }

    private func loadCache<T: Codable>(_ key: String, as type: T.Type) async -> T? {
        guard let raw = UserDefaults.standard.data(forKey: key),
              let env = try? JSONDecoder().decode(CacheEnvelope<T>.self, from: raw)
        else { return nil }
        if Date().timeIntervalSince1970 - env.ts > TTL_MS { return nil }
        return env.data
    }

    private func readOutbox() async -> [LabourOutboxItem] {
        guard let raw     = UserDefaults.standard.data(forKey: OUTBOX_KEY),
              let decoded = try? JSONDecoder().decode([LabourOutboxItem].self, from: raw)
        else { return [] }
        return decoded
    }

    private func writeOutbox(_ items: [LabourOutboxItem]) async {
        if let encoded = try? JSONEncoder().encode(items) { UserDefaults.standard.set(encoded, forKey: OUTBOX_KEY) }
    }

    private func computeNextAttemptTs(attempts: Int) -> TimeInterval {
        let base   = BACKOFF_BASE_MS * pow(2.0, Double(min(attempts, 10)))
        let jitter = Double(Int.random(in: 0...2000))
        return Date().timeIntervalSince1970 * 1000 + base + jitter
    }

    func updatePendingCount() async {
        pendingCount = await readOutbox().count
    }

    func enqueueOutbox(payload: LabourDailyWorkPayload) async -> String {
        var list  = await readOutbox()
        let nowMs = Date().timeIntervalSince1970 * 1000
        let item  = LabourOutboxItem(id: "\(Int(nowMs))_\(UUID().uuidString)", url: "\(API_BASE)/daily-work",
                                     method: "POST", headers: ["Content-Type": "application/json"],
                                     body: payload, createdAt: nowMs, attempts: 0, nextAttemptAt: nowMs)
        list.append(item)
        await writeOutbox(list)
        pendingCount = list.count
        return item.id
    }

    func tryProcessOutbox(reason: String) { Task { await processOutbox(reason: reason) } }

    func processOutbox(reason: String) async {
        guard !outboxSendingLock, isConnected == true else { return }
        outboxSendingLock = true
        defer { outboxSendingLock = false }

        var queue    = await readOutbox()
        pendingCount = queue.count
        let nowMs    = Date().timeIntervalSince1970 * 1000

        for item in queue.filter({ $0.nextAttemptAt <= nowMs }) {
            do {
                var req = URLRequest(url: URL(string: item.url)!)
                req.httpMethod = item.method; req.timeoutInterval = 30
                item.headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
                req.httpBody = try JSONEncoder().encode(item.body)
                let (_, response) = try await URLSession.shared.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                if (200..<300).contains(status) {
                    queue.removeAll { $0.id == item.id }
                } else if let idx = queue.firstIndex(where: { $0.id == item.id }) {
                    queue[idx].attempts += 1
                    if queue[idx].attempts >= MAX_RETRIES { queue.remove(at: idx) }
                    else { queue[idx].nextAttemptAt = computeNextAttemptTs(attempts: queue[idx].attempts) }
                }
            } catch {
                if let idx = queue.firstIndex(where: { $0.id == item.id }) {
                    queue[idx].attempts += 1
                    if queue[idx].attempts >= MAX_RETRIES { queue.remove(at: idx) }
                    else { queue[idx].nextAttemptAt = computeNextAttemptTs(attempts: queue[idx].attempts) }
                }
            }
            await writeOutbox(queue)
            pendingCount = queue.count
        }
    }

    func fetchContractors() async {
        guard !projectID.isEmpty, !propertyID.isEmpty else { return }
        let ck = cacheKeyContractors()
        if isConnected == false {
            if let cached = await loadCache(ck, as: [ContractorDTO].self), !cached.isEmpty {
                contractors = cached; contractorName = cached[0].contractor_name; contractorId = cached[0].contractor_id
            }
            return
        }
        let url = "\(API_BASE)/manpower/assigned-contractors?project_id=\(projectID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? projectID)&property_id=\(propertyID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? propertyID)"
        do {
            let (data, response) = try await URLSession.shared.data(from: URL(string: url)!)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let raw = (try JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let arrAny = raw?["contractors"] as? [[String: Any]] ?? ((try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]) ?? []
            let normalized: [ContractorDTO] = arrAny.compactMap { item in
                let id = String(describing: item["contractor_id"] ?? item["id"] ?? "")
                let name = String(describing: item["contractor_name"] ?? item["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (!id.isEmpty && !name.isEmpty) ? ContractorDTO(contractor_id: id, contractor_name: name) : nil
            }
            let unique = Array(Dictionary(grouping: normalized, by: { "\($0.contractor_id)::\($0.contractor_name)" }).values.compactMap(\.first))
            contractors = unique
            if let first = unique.first { contractorName = first.contractor_name; contractorId = first.contractor_id }
            await saveCache(ck, unique)
        } catch {
            if let cached = await loadCache(ck, as: [ContractorDTO].self), !cached.isEmpty {
                contractors = cached; contractorName = cached[0].contractor_name; contractorId = cached[0].contractor_id
            } else { showDialog("Failed to fetch assigned contractors", success: false) }
        }
    }

    func fetchLabors() async {
        guard !projectID.isEmpty, !propertyID.isEmpty else { return }
        let ck = cacheKeyLabours()
        if isConnected == false {
            if let cached = await loadCache(ck, as: [LabourDTO].self), !cached.isEmpty {
                labors = cached; labourName = cached[0].labor_name; labourId = cached[0].labor_id
            }
            return
        }
        let url = "\(API_BASE)/manpower/assigned-labors?project_id=\(projectID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? projectID)&property_id=\(propertyID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? propertyID)"
        do {
            let (data, response) = try await URLSession.shared.data(from: URL(string: url)!)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let object = try JSONSerialization.jsonObject(with: data)
            let rawArr = (object as? [String: Any])?["labors"] as? [[String: Any]] ?? (object as? [String: Any])?["labours"] as? [[String: Any]] ?? (object as? [[String: Any]]) ?? []
            let normalized: [LabourDTO] = rawArr.compactMap { item in
                let id = String(describing: item["labor_id"] ?? item["labour_id"] ?? item["id"] ?? "")
                let name = String(describing: item["labor_name"] ?? item["labour_name"] ?? item["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (!id.isEmpty && !name.isEmpty) ? LabourDTO(labor_id: id, labor_name: name) : nil
            }
            let unique = Array(Dictionary(grouping: normalized, by: { "\($0.labor_id)::\($0.labor_name)" }).values.compactMap(\.first))
            labors = unique
            if let first = unique.first { labourName = first.labor_name; labourId = first.labor_id }
            await saveCache(ck, unique)
        } catch {
            if let cached = await loadCache(ck, as: [LabourDTO].self), !cached.isEmpty {
                labors = cached; labourName = cached[0].labor_name; labourId = cached[0].labor_id
            } else { showDialog("Failed to fetch assigned labors", success: false) }
        }
    }

    func fetchWorkTypes() async {
        let ck = cacheKeyWorkTypes()
        if isConnected == false {
            if let cached = await loadCache(ck, as: [WorkTypeDTO].self), !cached.isEmpty { workTypes = cached; workerType = cached[0].work_type_name }
            return
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: URL(string: "\(API_BASE)/work-types")!)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let mapped: [WorkTypeDTO] = (object?["work_types"] as? [[String: Any]] ?? []).compactMap { item in
                let id = String(describing: item["work_type_id"] ?? "")
                let name = String(describing: item["work_type_name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (!id.isEmpty && !name.isEmpty) ? WorkTypeDTO(work_type_id: id, work_type_name: name) : nil
            }
            workTypes = mapped
            if let first = mapped.first { workerType = first.work_type_name }
            await saveCache(ck, mapped)
        } catch {
            if let cached = await loadCache(ck, as: [WorkTypeDTO].self), !cached.isEmpty { workTypes = cached; workerType = cached[0].work_type_name }
            else { showDialog("Failed to fetch work types", success: false) }
        }
    }

    func fetchPhases() async {
        guard !propertyID.isEmpty else { return }
        let ck = cacheKeyPhases()
        if isConnected == false {
            if let cached = await loadCache(ck, as: [PhaseDTO].self), !cached.isEmpty { phases = cached }
            return
        }
        let url = "\(API_BASE)/properties/\(propertyID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? propertyID)/schedule"
        do {
            let (data, response) = try await URLSession.shared.data(from: URL(string: url)!)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let object = try JSONSerialization.jsonObject(with: data)
            let arr = (object as? [String: Any])?["schedule"] as? [[String: Any]] ?? (object as? [String: Any])?["phases"] as? [[String: Any]] ?? (object as? [[String: Any]]) ?? []
            let normalized: [PhaseDTO] = arr.compactMap { item in
                let phaseID   = String(describing: item["scheduleid"] ?? item["phase_id"] ?? item["id"] ?? "")
                let phaseName = String(describing: item["phasename"] ?? item["phase_name"] ?? item["phase"] ?? item["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let status    = String(describing: item["status"] ?? item["phase_status"] ?? item["phaseStatus"] ?? "").lowercased()
                return (!phaseID.isEmpty && !phaseName.isEmpty) ? PhaseDTO(phase_id: phaseID, phase_name: phaseName, status: status) : nil
            }
            let inProgress = normalized.filter { ["in progress", "in_progress", "inprogress"].contains(($0.status ?? "").lowercased()) }
            phases = inProgress
            await saveCache(ck, inProgress)
        } catch {
            if let cached = await loadCache(ck, as: [PhaseDTO].self), !cached.isEmpty { phases = cached }
            else { showDialog("Failed to fetch phases", success: false) }
        }
    }

    func calculateCurrentWeekDates() {
        let now = Date(); let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var startOfWeek = today
        let weekday = cal.component(.weekday, from: today)
        let delta = weekday - cal.firstWeekday
        if let d = cal.date(byAdding: .day, value: -delta, to: today) { startOfWeek = d }
        currentWeekDates = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: startOfWeek) }
        selectedDate = today
    }

    func showDialog(_ message: String, success: Bool) {
        dialogMessage = message; dialogVisible = true; isSuccess = success
    }

    func resetFields() {
        contractorOrLabour = .contractor
        contractorName = contractors.first?.contractor_name ?? ""
        contractorId   = contractors.first?.contractor_id   ?? ""
        labourName     = labors.first?.labor_name           ?? ""
        labourId       = labors.first?.labor_id             ?? ""
        contractorType = .contractor; unitType = .sqft; unitEntries = [.make(.sqft)]
        workerType = workTypes.first?.work_type_name ?? ""
        workDurationType = .hourly; dayType = .none; numHours = "0"
        skilledCount = ""; unskilledCount = ""; sqUnit = "0"
        selectedDate = Calendar.current.startOfDay(for: Date())
        remarks = ""; phaseId = ""; phaseName = ""
    }

    func collectMissingFields() -> [String] {
        var missing: [String] = []
        if projectID.isEmpty  { missing.append("Project") }
        if propertyID.isEmpty { missing.append("Property") }
        if selectedDate == nil { missing.append("Date") }
        if contractorOrLabour == .contractor {
            if contractorId.isEmpty || contractorName.isEmpty { missing.append("Contractor Name") }
            if contractorType == .contractor && !needsUnitTable {
                if !isNonNegativeNumber(sqUnit) { missing.append("Quantity") }
            }
        } else {
            if labourId.isEmpty || labourName.isEmpty { missing.append("Labour Name") }
        }
        if workDurationType == .hourly {
            if !isNonNegativeNumber(numHours) { missing.append("Number of Hours") }
        } else {
            if dayType == .none { missing.append("Day Type") }
        }
        if !needsUnitTable && skilledCount.isEmpty && unskilledCount.isEmpty { missing.append("Skilled/Unskilled Counts") }
        if phaseId.isEmpty { missing.append("Phase") }
        return missing
    }

    private func buildPayloadForUnit(unit: UnitType, qtyStr: String, skilledStr: String? = nil, unskilledStr: String? = nil) -> LabourDailyWorkPayload {
        let qty = Double(qtyStr) ?? 0
        let skilled   = needsUnitTable ? (Int(skilledStr   ?? "") ?? 0) : (Int(skilledCount)   ?? 0)
        let unskilled = needsUnitTable ? (Int(unskilledStr ?? "") ?? 0) : (Int(unskilledCount) ?? 0)
        return LabourDailyWorkPayload(
            project_id: projectID, property_id: propertyID,
            engineer_id: engineerCode, engineer_name: engineerName.isEmpty ? nil : engineerName,
            contractor_id:   contractorOrLabour == .contractor ? contractorId   : nil,
            contractor_name: contractorOrLabour == .contractor ? contractorName : nil,
            labour_id:       contractorOrLabour == .labour     ? labourId       : nil,
            labour_name:     contractorOrLabour == .labour     ? labourName     : nil,
            date: selectedDate.map { toLocalYMD($0) },
            hours_worked: Double(numHours) ?? 0,
            contractor_type: contractorOrLabour == .contractor ? contractorType.rawValue : "",
            remarks:             contractorType == .nmr ? nil : remarks,
            work_duration_type:  contractorType == .nmr ? nil : workDurationType.rawValue,
            day_type:            contractorType == .nmr ? nil : (dayType == .none ? "" : dayType.rawValue),
            num_workers: needsUnitTable ? (skilled + unskilled) : ((Int(skilledCount) ?? 0) + (Int(unskilledCount) ?? 0)),
            entry_type: entryType.rawValue,
            skilled_count: skilled, unskilled_count: unskilled,
            phase_id: phaseId, phase_name: phaseName,
            unit_type: unit.rawValue,
            work_completed_sqft:          unit == .cubic ? 0 : qty,
            work_completed_cubic_meter:   unit == .cubic ? qty : 0
        )
    }

    func handleSubmit() async {
        var missing = collectMissingFields()
        if needsUnitTable {
            if unitEntries.isEmpty { missing.append("Unit of Measurements") }
            else {
                for (idx, row) in unitEntries.enumerated() {
                    if !isNonNegativeNumber(row.quantity)       { missing.append("Quantity (Row \(idx + 1))") }
                    if !isNonNegativeNumber(row.skilled_count)  { missing.append("Skilled Count (Row \(idx + 1))") }
                    if !isNonNegativeNumber(row.unskilled_count){ missing.append("Unskilled Count (Row \(idx + 1))") }
                    let rowTotal = (Int(row.skilled_count) ?? 0) + (Int(row.unskilled_count) ?? 0)
                    if rowTotal <= 0 { missing.append("Workers (Row \(idx + 1))") }
                }
            }
        } else if contractorOrLabour == .contractor, contractorType == .contractor {
            if !isNonNegativeNumber(sqUnit) { missing.append("Quantity") }
        }
        if !missing.isEmpty { showDialog("Please fill: \(missing.joined(separator: ", "))", success: false); return }

        if needsUnitTable { await submitMultipleRows() }
        else              { await submitSingleRow()    }
    }

    private func submitMultipleRows() async {
        let rows = unitEntries
        if isConnected == false {
            for row in rows { _ = await enqueueOutbox(payload: buildPayloadForUnit(unit: row.unit_type, qtyStr: row.quantity, skilledStr: row.skilled_count, unskilledStr: row.unskilled_count)) }
            await updatePendingCount(); isSuccess = true
            showDialog("No internet. Saved \(rows.count) unit row\(rows.count == 1 ? "" : "s") offline — we'll send when you're back online.", success: true)
            resetFields(); return
        }
        var results: [(row: Int, ok: Bool)] = []
        for (idx, row) in rows.enumerated() {
            let payload = buildPayloadForUnit(unit: row.unit_type, qtyStr: row.quantity, skilledStr: row.skilled_count, unskilledStr: row.unskilled_count)
            do {
                var req = URLRequest(url: URL(string: "\(API_BASE)/daily-work")!)
                req.httpMethod = "POST"; req.timeoutInterval = 30
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONEncoder().encode(payload)
                let (_, response) = try await URLSession.shared.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                results.append((idx + 1, (200..<300).contains(status)))
                if !(200..<300).contains(status) { _ = await enqueueOutbox(payload: payload) }
            } catch { results.append((idx + 1, false)); _ = await enqueueOutbox(payload: payload) }
        }
        let failed = results.filter { !$0.ok }
        if failed.isEmpty {
            showDialog("Saved \(rows.count) unit row\(rows.count == 1 ? "" : "s") successfully!", success: true)
            resetFields(); tryProcessOutbox(reason: "multi_units_post_success_flush"); return
        }
        await updatePendingCount(); isSuccess = true
        showDialog("Saved \(rows.count - failed.count)/\(rows.count) rows. Failed rows saved offline — will retry automatically.", success: true)
        resetFields()
    }

    private func submitSingleRow() async {
        let payload = buildPayloadForUnit(unit: unitType, qtyStr: sqUnit)
        if isConnected == false {
            let id = await enqueueOutbox(payload: payload)
            await updatePendingCount(); isSuccess = true
            showDialog("No internet. Saved offline — we'll send it automatically when you're back online.", success: true)
            resetFields(); return
        }
        do {
            var req = URLRequest(url: URL(string: "\(API_BASE)/daily-work")!)
            req.httpMethod = "POST"; req.timeoutInterval = 30
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(payload)
            let (_, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            if (200..<300).contains(status) {
                isSuccess = true
                showDialog("\(contractorOrLabour.rawValue) details saved!", success: true)
                resetFields(); tryProcessOutbox(reason: "post_success_flush")
            } else {
                _ = await enqueueOutbox(payload: payload); await updatePendingCount(); isSuccess = true
                showDialog("Server failed. Saved offline — will retry automatically.", success: true)
                resetFields()
            }
        } catch {
            _ = await enqueueOutbox(payload: payload); await updatePendingCount(); isSuccess = true
            showDialog("Network error. Saved offline — will retry automatically.", success: true)
            resetFields()
        }
    }
}

// MARK: - View

struct LabourDetailsFormView: View {
    let projectId: String
    let propertyId: String
    let userDetailsJSON: String?

    var onBack: (() -> Void)? = nil
    var onHome: (() -> Void)? = nil
    // ADDED: matches TaskManagementFormView / PropertyRaiseIssueView pattern
    var onNavigateSection: ((Int) -> Void)? = nil

    @StateObject private var vm: LabourDetailsFormViewModel
    @StateObject private var network = LabourFormNetworkMonitor()
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSection: Int = 4   // 4 = Labour tab

    // ADDED: same footer items as TaskManagementFormView
    private let footerItems: [AppFooterNavItem] = [
        .init(id: 0, title: "Back",      iconName: "arrow-back-outline"),
        .init(id: 2, title: "Schedules", iconName: "calendar-outline"),
        .init(id: 3, title: "Inventory", iconName: "list-outline"),
        .init(id: 4, title: "Labour",    iconName: "people-outline"),
        .init(id: 5, title: "Documents", iconName: "document-text-outline"),
        .init(id: 7, title: "Review",    iconName: "construct-outline")
    ]

    init(projectId: String, propertyId: String, userDetailsJSON: String?,
         onBack: (() -> Void)? = nil,
         onHome: (() -> Void)? = nil,
         onNavigateSection: ((Int) -> Void)? = nil) {
        self.projectId          = projectId
        self.propertyId         = propertyId
        self.userDetailsJSON    = userDetailsJSON
        self.onBack             = onBack
        self.onHome             = onHome
        self.onNavigateSection  = onNavigateSection
        _vm = StateObject(wrappedValue: LabourDetailsFormViewModel(
            projectID: projectId, propertyID: propertyId, userDetailsJSON: userDetailsJSON))
    }

    var body: some View {
        VStack(spacing: 0) {
            // CHANGED: custom header — same style as TaskManagementFormView,
            // hides system nav bar so there's no duplicate back arrow.
            headerBar

            if vm.pendingCount > 0 {
                infoBanner(
                    title: "\(vm.pendingCount) item\(observedPlural(vm.pendingCount)) waiting to send",
                    subtitle: network.isConnected == true ? "Sending in the background…" : "Will auto-send when you're back online.",
                    bg: Color(red: 239/255, green: 246/255, blue: 255/255),
                    border: Color(red: 219/255, green: 234/255, blue: 254/255),
                    titleColor: Color(red: 30/255,  green: 58/255,  blue: 138/255),
                    subColor:   Color(red: 29/255,  green: 78/255,  blue: 216/255)
                )
            }

            if vm.showOfflineBanner {
                warnBanner("Offline — showing cached lists")
            }

            ScrollView {
                VStack(spacing: 14) { formCard }
                    .padding(14)
                    .padding(.bottom, 28)
            }
            .background(Color(red: 243/255, green: 244/255, blue: 246/255))

            // ADDED: same footer as TaskManagementFormView
            AppFooterNav(
                items: footerItems,
                selectedSection: selectedSection,
                online: network.isConnected ?? true,
                isDisabledOffline: { id in !(network.isConnected ?? true) && (id == 5 || id == 7) },
                onSelect: { item in
                    if item.id == 0 {
                        goBackSafe()
                    } else if !(network.isConnected ?? true) && (item.id == 5 || item.id == 7) {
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
        .background(Color(red: 243/255, green: 244/255, blue: 246/255).ignoresSafeArea())
        // CHANGED: hide system nav bar — our custom header replaces it entirely
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            vm.setConnectivity(network.isConnected)
            await vm.onAppear()
        }
        .onChange(of: network.isConnected) { connected in
            vm.setConnectivity(connected)
        }
        .onDisappear { Task { await vm.onDisappear() } }
        .alert("Status", isPresented: $vm.dialogVisible) {
            Button("OK", role: .cancel) { if vm.isSuccess { vm.resetFields() } }
        } message: {
            Text(vm.dialogMessage)
        }
    }

    // MARK: - Custom Header (same style as TaskManagementFormView)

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

            Text("Labour / Contractor")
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

    // MARK: - Form Card

    private var formCard: some View {
        VStack(spacing: 12) {
            if vm.contractorOrLabour == .contractor {
                field(label: "Contractor") {
                    dropdownMenu(current: vm.contractorName.isEmpty ? "Select Contractor" : vm.contractorName) {
                        if vm.contractors.isEmpty { Button("No contractors found") {} }
                        else {
                            ForEach(vm.contractors) { c in
                                Button(c.contractor_name) { vm.contractorName = c.contractor_name; vm.contractorId = c.contractor_id }
                            }
                        }
                    }
                }
            } else {
                field(label: "Labour") {
                    dropdownMenu(current: vm.labourName.isEmpty ? "Select Labour" : vm.labourName) {
                        if vm.labors.isEmpty { Button("No labors found") {} }
                        else {
                            ForEach(vm.labors) { l in
                                Button(l.labor_name) { vm.labourName = l.labor_name; vm.labourId = l.labor_id }
                            }
                        }
                    }
                }
            }

            field(label: "Project Phase") {
                dropdownMenu(current: vm.phaseName.isEmpty ? "Select Phase" : vm.phaseName) {
                    if vm.phases.isEmpty { Button("No in-progress phases") {} }
                    else {
                        ForEach(vm.phases) { p in
                            Button(p.phase_name) { vm.phaseId = p.phase_id; vm.phaseName = p.phase_name }
                        }
                    }
                }
            }

            twoCol(
                left: {
                    field(label: "Billing Duration") {
                        dropdownMenu(current: vm.workDurationType == .hourly ? "Hourly" : "Daily") {
                            Button("Hourly") { vm.workDurationType = .hourly; vm.dayType = .none }
                            Button("Daily")  { vm.workDurationType = .daily;  vm.numHours = "0"; vm.dayType = .full }
                        }
                    }
                },
                right: {
                    field(label: "Contract Category") {
                        dropdownMenu(current: vm.contractorType.rawValue) {
                            Button("Contractor") { vm.contractorType = .contractor }
                            Button("NMR")        { vm.contractorType = .nmr }
                        }
                    }
                }
            )

            twoCol(
                left: {
                    field(label: "Start Date") {
                        dropdownMenu(current: formatDDMMYYYY(vm.selectedDate)) {
                            ForEach(vm.currentWeekDates, id: \.self) { d in
                                Button(formatDDMMYYYY(d)) { vm.selectedDate = d }
                            }
                        }
                    }
                },
                right: {
                    field(label: "Work Type") {
                        dropdownMenu(current: vm.entryType.rawValue) {
                            ForEach(EntryType.allCases) { t in Button(t.rawValue) { vm.entryType = t } }
                        }
                    }
                }
            )

            if !vm.needsUnitTable {
                twoCol(
                    left: {
                        field(label: "No. Skilled Workers") { textFieldBox("0", text: $vm.skilledCount, keyboard: .numberPad) }
                    },
                    right: {
                        field(label: "No. Unskilled Workers") { textFieldBox("0", text: $vm.unskilledCount, keyboard: .numberPad) }
                    }
                )
                twoCol(
                    left: {
                        field(label: "No. of Workers") { readOnlyBox("\(vm.totalWorkers)") }
                    },
                    right: {
                        field(label: "Total Work Hours") {
                            if vm.workDurationType == .hourly {
                                textFieldBox("0", text: $vm.numHours, keyboard: .decimalPad)
                            } else {
                                dropdownMenu(current: vm.dayType.label) {
                                    Button("Half Day") { vm.dayType = .half; vm.numHours = "4" }
                                    Button("Full Day") { vm.dayType = .full; vm.numHours = "8" }
                                }
                            }
                        }
                    }
                )
            } else {
                twoCol(
                    left: {
                        field(label: "Total Workers") { readOnlyBox("\(vm.totalWorkers)") }
                    },
                    right: {
                        field(label: "Total Work Hours") {
                            if vm.workDurationType == .hourly {
                                textFieldBox("0", text: $vm.numHours, keyboard: .decimalPad)
                            } else {
                                dropdownMenu(current: vm.dayType.label) {
                                    Button("Half Day") { vm.dayType = .half; vm.numHours = "4" }
                                    Button("Full Day") { vm.dayType = .full; vm.numHours = "8" }
                                }
                            }
                        }
                    }
                )
            }

            if vm.needsUnitTable { unitsTable }

            field(label: "Remarks / Notes") {
                TextEditor(text: $vm.remarks)
                    .frame(minHeight: 90).padding(8).scrollContentBackground(.hidden)
                    .background(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1))
            }

            Button {
                Task { await vm.handleSubmit() }
            } label: {
                Text("Submit")
                    .font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 37/255, green: 99/255, blue: 235/255)))
            }
            .padding(.top, 4)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1))
    }

    private var unitsTable: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Unit of Measurements").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                Spacer()
                Button {
                    vm.unitEntries.append(.make(vm.unitEntries.last?.unit_type ?? .sqft))
                } label: {
                    HStack(spacing: 4) { Image(systemName: "plus"); Text("Add") }
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 37/255, green: 99/255, blue: 235/255)))
                }
            }

            HStack(spacing: 5) {
                Text("Unit Type").frame(width: 120, alignment: .leading)
                Text("Qty").frame(width: 50, alignment: .center)
                Text("Skilled").frame(width: 45, alignment: .center)
                Text("Unskilled").frame(width: 45, alignment: .center)
                Color.clear.frame(width: 30, height: 1)
            }
            .font(.system(size: 10, weight: .bold)).foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))

            ForEach(Array(vm.unitEntries.enumerated()), id: \.element.id) { idx, row in
                HStack(spacing: 5) {
                    dropdownMenu(current: row.unit_type.label) {
                        ForEach(UnitType.allCases) { unit in
                            Button(unit.label) {
                                if let i = vm.unitEntries.firstIndex(where: { $0.id == row.id }) {
                                    vm.unitEntries[i].unit_type = unit
                                }
                            }
                        }
                    }.frame(width: 120)

                    textFieldBox("0", text: Binding(
                        get: { vm.unitEntries.first(where: { $0.id == row.id })?.quantity ?? "" },
                        set: { if let i = vm.unitEntries.firstIndex(where: { $0.id == row.id }) { vm.unitEntries[i].quantity = $0 } }
                    ), keyboard: .decimalPad).frame(width: 50)

                    textFieldBox("0", text: Binding(
                        get: { vm.unitEntries.first(where: { $0.id == row.id })?.skilled_count ?? "" },
                        set: { if let i = vm.unitEntries.firstIndex(where: { $0.id == row.id }) { vm.unitEntries[i].skilled_count = $0 } }
                    ), keyboard: .numberPad).frame(width: 45)

                    textFieldBox("0", text: Binding(
                        get: { vm.unitEntries.first(where: { $0.id == row.id })?.unskilled_count ?? "" },
                        set: { if let i = vm.unitEntries.firstIndex(where: { $0.id == row.id }) { vm.unitEntries[i].unskilled_count = $0 } }
                    ), keyboard: .numberPad).frame(width: 45)

                    Button {
                        guard vm.unitEntries.count > 1 else { return }
                        vm.unitEntries.removeAll { $0.id == row.id }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(vm.unitEntries.count == 1 ? Color.gray : Color.red)
                            .frame(width: 46, height: 42)
                            .background(RoundedRectangle(cornerRadius: 14)
                                .stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1))
                    }
                    .disabled(vm.unitEntries.count == 1).frame(width: 30)
                }
            }        }
        .padding(.vertical, 4)
    }

    // MARK: - Reusable UI Components

    private func field<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(red: 107/255, green: 114/255, blue: 128/255))
            content()
        }
    }

    private func twoCol<L: View, R: View>(@ViewBuilder left: () -> L, @ViewBuilder right: () -> R) -> some View {
        HStack(alignment: .top, spacing: 12) {
            left().frame(maxWidth: .infinity, alignment: .leading)
            right().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func textFieldBox(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1))
            #if os(iOS)
            .keyboardType(keyboard).textInputAutocapitalization(.never).autocorrectionDisabled(true)
            #endif
            .font(.system(size: 11))
    }

    private func readOnlyBox(_ value: String) -> some View {
        HStack {
            Text(value).font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
            Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 249/255, green: 250/255, blue: 251/255)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1))
    }

    private func dropdownMenu<C: View>(current: String, @ViewBuilder content: () -> C) -> some View {
        Menu { content() } label: {
            HStack {
                Text(current).font(.system(size: 11)).foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255)).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 229/255, green: 231/255, blue: 235/255), lineWidth: 1))
        }
    }

    private func infoBanner(title: String, subtitle: String, bg: Color, border: Color, titleColor: Color, subColor: Color) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 13, weight: .heavy)).foregroundStyle(titleColor)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(subColor)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 12)
        .background(bg).overlay(Rectangle().fill(border).frame(height: 1), alignment: .bottom)
    }

    private func warnBanner(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .heavy))
            .foregroundStyle(Color(red: 146/255, green: 64/255, blue: 14/255))
            .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 12)
            .background(Color(red: 254/255, green: 243/255, blue: 199/255))
            .overlay(Rectangle().fill(Color(red: 253/255, green: 230/255, blue: 138/255)).frame(height: 1), alignment: .bottom)
    }
}

// MARK: - Preview

#Preview {
    LabourDetailsFormView(
        projectId: "PROJECT_001",
        propertyId: "PROPERTY_001",
        userDetailsJSON: #"{"employee_code":"EMP001","employee_name":"Jaswanth"}"#
    )
}
