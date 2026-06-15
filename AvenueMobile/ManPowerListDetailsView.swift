// ManPowerListDetailsView.swift
// SwiftUI port of RN ManPowerListDetails
// iOS 16+
// Single-file: lightweight dynamic mapping using JSONSerialization

import SwiftUI
import Combine

// MARK: - Model types we control

struct WorkLog: Identifiable, Hashable {
    let id = UUID()
    let date: String
    let projectName: String
    let projectId: String
    let propertyName: String
    let propertyId: String
    let paymentMode: String
    let dayType: String
    let hoursWorked: String
    let sqftDone: String
    let remarks: String
    let createdAt: String
    let createdByEngineerName: String
    let createdByEngineerId: String
}

struct WorkerSummaryModel {
    let type: String
    let contractorName: String
    let laborName: String
    let phone: String
    let paymentType: String
    let totalHoursWorked: String
    let totalSqftCompleted: String
    let propertiesWorkedOn: [String]

    // For tiles
    let dailyHoursDates: [String]      // keys of daily_hours_summary (strings, e.g. dates)
    let attendanceDates: [String]      // keys of attendance_dates

    // Detailed logs
    let workLogs: [WorkLog]
}

// MARK: - ViewModel

@MainActor
final class ManPowerListDetailsVM: ObservableObject {
    @Published var loading = true
    @Published var summary: WorkerSummaryModel?
    @Published var errorText: String?

    // Filters
    @Published var searchQuery: String = ""
    @Published var startDate: Date? = nil
    @Published var endDate: Date? = nil
    var isFilterActive: Bool { startDate != nil || endDate != nil }

    // Modals
    @Published var showFilterSheet = false
    enum StatModalType: String, Identifiable { case attendance, half, full, total
        var id: String { rawValue }
    }
    @Published var openStatModal: StatModalType? = nil
    @Published var selectedLog: WorkLog? = nil

    let workerId: String

    init(workerId: String) {
        self.workerId = workerId
    }

    func onAppear() {
        Task { await fetchSummary() }
    }

    func fetchSummary() async {
        guard let url = URL(string: "https://prod.datso.io/worker/\(workerId)/summary") else {
            self.loading = false
            self.errorText = "Invalid worker id."
            return
        }
        do {
            print("[ManPowerDetails] GET \(url.absoluteString)")
            let (data, resp) = try await URLSession.shared.data(from: url)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            print("[ManPowerDetails] status=\(status)")
            if let snippet = String(data: data.prefix(1024), encoding: .utf8) {
                print("[ManPowerDetails] body[0..1KB]=\(snippet)")
            }

            guard status >= 200 && status < 300 else {
                self.loading = false
                self.errorText = "Failed to load worker details. (\(status))"
                return
            }

            // Try to parse; allow for envelopes like { data: {...} } or { worker: {...} }
            let any = try JSONSerialization.jsonObject(with: data, options: [])
            let root = any as? [String: Any] ?? [:]

            let payload: [String: Any]
            if let inner = root["data"] as? [String: Any] {
                payload = inner
            } else if let inner = root["worker"] as? [String: Any] {
                payload = inner
            } else {
                payload = root
            }

            let mapped = Self.mapSummary(payload)
            self.summary = mapped
            if self.summary == nil {
                self.errorText = "No summary found for this worker."
            }
            self.loading = false
        } catch {
            self.loading = false
            self.errorText = "Failed to load worker details."
            print("[ManPowerDetails] error=\(error)")
        }
    }

    // MARK: Mapping

    static func mapSummary(_ dict: [String: Any]) -> WorkerSummaryModel? {
        // If dict is empty, return nil to trigger error state
        if dict.isEmpty { return nil }

        let type = (dict["type"] as? String) ?? ""
        let contractorName = (dict["contractor_name"] as? String) ?? ""
        let laborName = (dict["labor_name"] as? String) ?? (dict["labour_name"] as? String) ?? ""
        let phone = (dict["phone"] as? String) ?? ""
        let paymentType = (dict["payment_type"] as? String) ?? ""
        let totalHoursWorked = String(describing: dict["total_hours_worked"] ?? "N/A")
        let totalSqftCompleted = String(describing: dict["total_sqft_completed"] ?? "N/A")
        let propertiesWorkedOn = (dict["properties_worked_on"] as? [String]) ?? []

        let dailyHoursSummary = (dict["daily_hours_summary"] as? [String: Any]) ?? [:]
        let attendanceDatesObj = (dict["attendance_dates"] as? [String: Any]) ?? [:]

        let logsAny = (dict["work_log_details"] as? [[String: Any]]) ?? []
        let logs: [WorkLog] = logsAny.map { l in
            WorkLog(
                date: String(describing: l["date"] ?? ""),
                projectName: String(describing: l["project_name"] ?? "N/A"),
                projectId: String(describing: l["project_id"] ?? "N/A"),
                propertyName: String(describing: l["property_name"] ?? "N/A"),
                propertyId: String(describing: l["property_id"] ?? "N/A"),
                paymentMode: String(describing: l["payment_mode"] ?? "N/A"),
                dayType: String(describing: l["day_type"] ?? ""),
                hoursWorked: String(describing: l["hours_worked"] ?? "N/A"),
                sqftDone: String(describing: l["sqft_done"] ?? "N/A"),
                remarks: String(describing: l["remarks"] ?? "N/A"),
                createdAt: String(describing: l["created_at"] ?? "N/A"),
                createdByEngineerName: String(describing: l["created_by_engineer_name"] ?? "N/A"),
                createdByEngineerId: String(describing: l["created_by_engineer_id"] ?? "N/A")
            )
        }

        return WorkerSummaryModel(
            type: type,
            contractorName: contractorName,
            laborName: laborName,
            phone: phone,
            paymentType: paymentType,
            totalHoursWorked: totalHoursWorked,
            totalSqftCompleted: totalSqftCompleted,
            propertiesWorkedOn: propertiesWorkedOn,
            dailyHoursDates: Array(dailyHoursSummary.keys),
            attendanceDates: Array(attendanceDatesObj.keys),
            workLogs: logs
        )
    }

    // MARK: Filtering

    private func normalizeStart(_ date: Date?) -> Date? {
        guard let d = date else { return nil }
        var cal = Calendar.current
        var comps = cal.dateComponents([.year,.month,.day], from: d)
        comps.hour = 0; comps.minute = 0; comps.second = 0; comps.nanosecond = 0
        return cal.date(from: comps)
    }

    private func normalizeEnd(_ date: Date?) -> Date? {
        guard let d = date else { return nil }
        var cal = Calendar.current
        var comps = cal.dateComponents([.year,.month,.day], from: d)
        comps.hour = 23; comps.minute = 59; comps.second = 59
        return cal.date(from: comps)
    }

    func filteredLogs() -> [WorkLog] {
        guard let s = summary else { return [] }
        let text = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let start = normalizeStart(startDate)
        let end = normalizeEnd(endDate)

        return s.workLogs.filter { log in
            // Date range
            let logDate = Self.parseAPIDate(log.date) ?? Date.distantPast
            if let st = start, logDate < st { return false }
            if let ed = end, logDate > ed { return false }

            // Search
            if text.isEmpty { return true }
            let hay = [
                log.propertyName,
                log.projectName,
                log.remarks,
                log.paymentMode,
                log.dayType,
                log.date
            ].joined(separator: " ").lowercased()
            return hay.contains(text)
        }
    }

    // MARK: Utils

    static func parseAPIDate(_ raw: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        if let d = f.date(from: raw) { return d }
        return ISO8601DateFormatter().date(from: raw)
    }

    func formatDateDDMMYYYY(_ raw: String) -> String {
        guard let d = Self.parseAPIDate(raw) else { return raw.isEmpty ? "N/A" : raw }
        let f = DateFormatter()
        f.dateFormat = "dd-MM-yyyy"
        return f.string(from: d)
    }

    func formatCreatedAt(_ val: String?) -> String {
        val?.isEmpty == false ? val! : "N/A"
    }

    func resetFilters() {
        startDate = nil
        endDate = nil
    }
}

// MARK: - View

struct ManPowerListDetailsView: View {
    @StateObject private var vm: ManPowerListDetailsVM
    @Environment(\.dismiss) private var dismiss

    init(workerId: String) {
        _vm = StateObject(wrappedValue: ManPowerListDetailsVM(workerId: workerId))
    }

    var body: some View {
        Group {
            if vm.loading {
                VStack(spacing: 10) {
                    ProgressView().progressViewStyle(.circular)
                    Text("Loading worker details...")
                        .foregroundColor(Color(hex: "#4A90E2"))
                        .font(.system(size: 16))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: "#F9F9F9"))
            } else if let s = vm.summary {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header

                        Text(vm.summary?.type == "contractor" ? "Contractor Summary" : "Labor Summary")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(Color(hex: "#2b2b2b"))

                        // Summary card
                        Card {
                            DetailRow(label: "Name :", value: (s.type == "contractor" ? s.contractorName : (s.laborName.isEmpty ? "N/A" : s.laborName)))
                            DetailRow(label: "Type :", value: s.type.isEmpty ? "N/A" : s.type)
                            DetailRow(label: "Phone :", value: s.phone.isEmpty ? "N/A" : s.phone)
                            DetailRow(label: "Payment Type :", value: s.paymentType.isEmpty ? "N/A" : s.paymentType)
                            DetailRow(label: "Hours Worked :", value: s.totalHoursWorked)
                            DetailRow(label: "Sqft Done :", value: s.totalSqftCompleted)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Properties Worked :")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Color(hex: "#444"))
                                Text(
                                    s.propertiesWorkedOn.isEmpty ? "N/A" : s.propertiesWorkedOn.joined(separator: ",\n")
                                )
                                .font(.system(size: 14))
                                .foregroundColor(Color(hex: "#555"))
                                .lineSpacing(4)
                            }
                        }

                        // Quick stats
                        HStack(spacing: 8) {
                            StatBox(
                                count: s.dailyHoursDates.count,
                                label: "Days Worked",
                                onTap: { vm.openStatModal = .total }
                            )
                            StatBox(
                                count: s.attendanceDates.count,
                                label: "Attendance",
                                onTap: { vm.openStatModal = .attendance }
                            )
                            StatBox(
                                count: s.workLogs.filter { $0.dayType.lowercased() == "full" }.count,
                                label: "Full Days",
                                onTap: { vm.openStatModal = .full }
                            )
                            StatBox(
                                count: s.workLogs.filter { $0.dayType.lowercased() == "half" }.count,
                                label: "Half Days",
                                onTap: { vm.openStatModal = .half }
                            )
                        }
                        .padding(.top, 4)

                        // Search + Filter
                        HStack(alignment: .center, spacing: 8) {
                            TextField("Search property, remarks, work type or date", text: $vm.searchQuery)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .disableAutocorrection(true)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#ccc")))
                                .font(.system(size: 14))
                            if !vm.searchQuery.isEmpty {
                                Button {
                                    vm.searchQuery = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(Color(hex: "#999"))
                                        .font(.system(size: 18))
                                }
                            }
                            Button {
                                if vm.isFilterActive { vm.resetFilters() }
                                else { vm.showFilterSheet = true }
                            } label: {
                                Image(systemName: vm.isFilterActive ? "xmark.circle" : "line.3.horizontal.decrease.circle")
                                    .foregroundColor(vm.isFilterActive ? Color(hex: "#E53935") : Color(hex: "#4A90E2"))
                                    .font(.system(size: 22))
                            }
                        }
                        .padding(.top, 4)

                        // Work Logs
                        let logs = vm.filteredLogs()
                        Text("Work Logs (\(logs.count))")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(Color(hex: "#2b2b2b"))
                            .padding(.top, 4)

                        if logs.isEmpty {
                            Text("No work logs found in selected range.")
                                .foregroundColor(Color(hex: "#999"))
                                .italic()
                                .padding(.top, 6)
                        } else {
                            VStack(spacing: 12) {
                                ForEach(logs) { log in
                                    Button {
                                        vm.selectedLog = log
                                    } label: {
                                        Card {
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text("\(vm.formatDateDDMMYYYY(log.date)) • \(log.projectName) • \(log.propertyName)")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundColor(Color(hex: "#333"))

                                                HStack(spacing: 8) {
                                                    Badge(text: log.paymentMode.uppercased(),
                                                          style: paymentStyle(for: log.paymentMode))
                                                    if log.paymentMode.lowercased() == "daily" {
                                                        Badge(text: (log.dayType.lowercased() == "half" ? "HALF DAY" : "FULL DAY"),
                                                              style: log.dayType.lowercased() == "half" ? .halfDay : .fullDay)
                                                    }
                                                }

                                                Text("Hours: \(log.hoursWorked) | Sqft: \(log.sqftDone)")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(log.paymentMode.lowercased() == "hourly" ? Color(hex: "#2E7D32") : Color(hex: "#555"))
                                                    .fontWeight(log.paymentMode.lowercased() == "hourly" ? .bold : .regular)

                                                Text("Remarks: \(log.remarks.isEmpty ? "N/A" : log.remarks)")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(Color(hex: "#555"))
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
                .background(Color(hex: "#F9F9F9"))
                .sheet(isPresented: $vm.showFilterSheet) {
                    DateFilterSheet(
                        startDate: $vm.startDate,
                        endDate: $vm.endDate,
                        onClose: { vm.showFilterSheet = false }
                    )
                    #if os(iOS)
                    .presentationDetents([.medium])
                    #endif
                }
                .sheet(item: $vm.openStatModal) { which in
                    StatDatesSheet(
                        title: "\(which.rawValue.uppercased()) DATES",
                        dates: datesFor(which),
                        format: vm.formatDateDDMMYYYY
                    )
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    #endif
                }
                .sheet(item: $vm.selectedLog) { log in
                    WorkLogDetailSheet(log: log, formatter: vm)
                    #if os(iOS)
                        .presentationDetents([.medium, .large])
                    #endif
                }
            } else {
                // Error state
                VStack(spacing: 12) {
                    Text(vm.errorText ?? "Something went wrong.")
                        .foregroundColor(.secondary)
                    Button("Go Back") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: "#F9F9F9"))
            }
        }
        .task { vm.onAppear() } // ensure fetch runs regardless of which branch is visible
        .navigationBarBackButtonHidden(true)
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.backward")
                    .foregroundColor(Color(hex: "#5a5a5c"))
                    .font(.system(size: 18, weight: .semibold))
            }
            Text("Man Power Summary")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(Color(hex: "#333"))
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "house.fill")
                    .foregroundColor(Color(hex: "#5a5a5c"))
                    .font(.system(size: 18, weight: .semibold))
            }
        }
    }

    // Build dates for the stats sheet
    private func datesFor(_ modal: ManPowerListDetailsVM.StatModalType) -> [String] {
        guard let s = vm.summary else { return [] }
        switch modal {
        case .total:
            return s.dailyHoursDates
        case .attendance:
            return s.attendanceDates
        case .full:
            return s.workLogs.filter { $0.dayType.lowercased() == "full" }.map { $0.date }
        case .half:
            return s.workLogs.filter { $0.dayType.lowercased() == "half" }.map { $0.date }
        }
    }

    private func paymentStyle(for mode: String) -> BadgeStyle {
        switch mode.lowercased() {
        case "hourly": return .hourly
        case "daily":  return .daily
        default:       return .neutral
        }
    }
}

// MARK: - Subviews

private struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 1)
        )
    }
}

private struct DetailRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(hex: "#444"))
            Spacer()
            Text(value)
                .font(.system(size: 14))
                .foregroundColor(Color(hex: "#555"))
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
        }
        .padding(.bottom, 4)
    }
}

private struct StatBox: View {
    let count: Int
    let label: String
    let onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Text("\(count)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color(hex: "#333"))
                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: "#666"))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: "#F2F4F6"))
            )
        }
    }
}

enum BadgeStyle {
    case neutral, hourly, daily, fullDay, halfDay
}

private struct Badge: View {
    let text: String
    let style: BadgeStyle

    var bg: Color {
        switch style {
        case .neutral: return Color(hex: "#EEEEEE")
        case .hourly:  return Color(hex: "#D6F5D6")
        case .daily:   return Color(hex: "#FFE9CC")
        case .fullDay: return Color(hex: "#E0E7FF")
        case .halfDay: return Color(hex: "#F3D9FA")
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(Color(hex: "#333"))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(bg)
            )
    }
}

// MARK: - Sheets

private struct DateFilterSheet: View {
    @Binding var startDate: Date?
    @Binding var endDate: Date?
    var onClose: () -> Void

    @State private var tempStart: Date? = nil
    @State private var tempEnd: Date? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("Start Date") {
                    DatePicker("",
                               selection: Binding(get: { tempStart ?? Date() },
                                                  set: { tempStart = $0 }),
                               in: ...Date.distantFuture,
                               displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, .current)
                    .onAppear { tempStart = startDate }
                }
                Section("End Date") {
                    DatePicker("",
                               selection: Binding(get: { tempEnd ?? Date() },
                                                  set: { tempEnd = $0 }),
                               in: ...Date.distantFuture,
                               displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, .current)
                    .onAppear { tempEnd = endDate }
                }
            }
            .navigationTitle("Filter by Date")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onClose() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        startDate = tempStart
                        endDate = tempEnd
                        onClose()
                    }
                }
            }
        }
    }
}

private struct StatDatesSheet: View {
    let title: String
    let dates: [String]
    let format: (String) -> String

    var body: some View {
        NavigationStack {
            List {
                if dates.isEmpty {
                    Text("No dates found")
                        .italic()
                        .foregroundColor(.secondary)
                } else {
                    ForEach(dates, id: \.self) { d in
                        Text(format(d))
                    }
                }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }
}

private struct WorkLogDetailSheet: View {
    let log: WorkLog
    let formatter: ManPowerListDetailsVM

    var body: some View {
        NavigationStack {
            List {
                row("Date", formatter.formatDateDDMMYYYY(log.date))
                row("Created At", formatter.formatCreatedAt(log.createdAt))
                row("Engineer", "\(log.createdByEngineerName) (\(log.createdByEngineerId))")
                row("Project", "\(log.projectName) [\(log.projectId)]")
                row("Property", "\(log.propertyName) [\(log.propertyId)]")
                row("Payment Mode", log.paymentMode, badge: formatterPaymentStyle(log.paymentMode))
                if log.paymentMode.lowercased() == "daily" {
                    row("Day Type", log.dayType.uppercased())
                }
                row("Hours Worked", log.hoursWorked)
                row("Sqft Done", log.sqftDone)
                row("Remarks", log.remarks.isEmpty ? "N/A" : log.remarks, multiline: true)
            }
            .navigationTitle("Work Log Details")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private func formatterPaymentStyle(_ mode: String) -> BadgeStyle {
        switch mode.lowercased() {
        case "hourly": return .hourly
        case "daily":  return .daily
        default:       return .neutral
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String, badge: BadgeStyle? = nil, multiline: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(hex: "#666"))
                .frame(width: 110, alignment: .leading)
            if let style = badge {
                Badge(text: value, style: style)
            } else {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: "#333"))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(multiline ? nil : 2)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Preview

struct ManPowerListDetailsView_Previews: PreviewProvider {
    static var previews: some View {
        ManPowerListDetailsView(workerId: "123")
    }
}

