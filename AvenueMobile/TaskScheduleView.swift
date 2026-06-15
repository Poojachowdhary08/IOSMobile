import SwiftUI
import Combine

// MARK: - Shared Schedule DTO used by TaskManagementFormView navigation

public struct ScheduleDTO: Codable, Hashable, Identifiable {
    public var id: Int { scheduleid }

    public let scheduleid: Int
    public let phasename: String
    public let status: String
    public let remarks: String?
    public let startdate: String
    public let enddate: String
    public let property_id: String?
    public let task_id: String?
}

// MARK: - Models

public struct TSUserDetails: Codable, Hashable {
    public let first_name: String?
    public let last_name: String?
    public let employee_code: String?
    public let email: String?
    public let job_title: String?
    public let phone_number: String?

    public init(
        first_name: String? = nil,
        last_name: String? = nil,
        employee_code: String? = nil,
        email: String? = nil,
        job_title: String? = nil,
        phone_number: String? = nil
    ) {
        self.first_name     = first_name
        self.last_name      = last_name
        self.employee_code  = employee_code
        self.email          = email
        self.job_title      = job_title
        self.phone_number   = phone_number
    }
}

public struct TSScheduleItem: Identifiable, Codable, Hashable {
    public var id: Int { scheduleid }
    public let scheduleid: Int
    public let phasename: String
    public let startdate: String
    public let enddate: String
    public let status: String
    public let remarks: String?
    public let task_id: String?
}

private struct TSScheduleEnvelope: Codable {
    let schedule: [Raw]?

    struct Raw: Codable {
        let scheduleid: FlexInt?
        let phasename: String?
        let startdate: String?
        let enddate: String?
        let status: String?
        let remarks: String?
        let task_id: FlexString?

        // task_id can arrive as Int or String from the API
        enum CodingKeys: String, CodingKey {
            case scheduleid, phasename, startdate, enddate, status, remarks, task_id
        }
    }
}

/// Decodes an Int that may arrive as either a JSON number or a JSON string.
private struct FlexInt: Codable {
    let value: Int
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self)    { value = i; return }
        if let s = try? c.decode(String.self), let i = Int(s) { value = i; return }
        throw DecodingError.typeMismatch(Int.self,
            .init(codingPath: decoder.codingPath, debugDescription: "Expected Int or String"))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(value)
    }
}

/// Decodes a String that may arrive as either a JSON string or a JSON number.
private struct FlexString: Codable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s; return }
        if let i = try? c.decode(Int.self)    { value = String(i); return }
        throw DecodingError.typeMismatch(String.self,
            .init(codingPath: decoder.codingPath, debugDescription: "Expected String or Int"))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(value)
    }
}

// MARK: - ViewModel

@MainActor
final class TSTaskScheduleVM: ObservableObject {

    enum Mode: String, CaseIterable, Identifiable {
        case day, week, month
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    let propertyId: String
    let user: TSUserDetails?

    @Published var mode: Mode = .week
    @Published var anchorDate = Date()
    @Published var all: [TSScheduleItem] = []
    @Published var loading = false
    @Published var error: String? = nil

    init(propertyId: String, user: TSUserDetails?) {
        self.propertyId = propertyId
        self.user = user
    }

    func fetch() async {
        guard !propertyId.isEmpty else { return }
        loading = true
        error   = nil
        defer { loading = false }

        do {
            let url = URL(string: "https://prod.datso.io/properties/\(propertyId)/schedule")!
            let (data, resp) = try await URLSession.shared.data(from: url)

            guard let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(TSScheduleEnvelope.self, from: data)

            let mapped: [TSScheduleItem] = (decoded.schedule ?? []).compactMap { r in
                guard
                    let id   = r.scheduleid?.value,
                    let name = r.phasename,
                    let sd   = r.startdate,
                    let ed   = r.enddate,
                    let st   = r.status
                else { return nil }

                return TSScheduleItem(
                    scheduleid: id,
                    phasename:  name,
                    startdate:  sd,
                    enddate:    ed,
                    status:     st,
                    remarks:    r.remarks,
                    task_id:    r.task_id?.value
                )
            }

            self.all = mapped

        } catch {
            self.error = "Failed to load schedules."
            self.all   = []
        }
    }

    // MARK: Date range helpers

    var visibleRange: ClosedRange<Date> {
        let cal = Calendar.current
        switch mode {
        case .day:
            let start = cal.startOfDay(for: anchorDate)
            let end   = cal.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-1)
            return start...end

        case .week:
            let weekStart = cal.date(
                from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: anchorDate)
            ) ?? anchorDate
            let start = cal.startOfDay(for: weekStart)
            let end   = cal.date(byAdding: .day, value: 7, to: start)!.addingTimeInterval(-1)
            return start...end

        case .month:
            let comps = cal.dateComponents([.year, .month], from: anchorDate)
            let start = cal.date(from: comps) ?? anchorDate
            let end   = cal.date(byAdding: DateComponents(month: 1), to: start)!.addingTimeInterval(-1)
            return start...end
        }
    }

    var events: [Event] { all.compactMap { Event.from($0) } }

    var visibleEvents: [Event] {
        let r = visibleRange
        return events
            .filter { $0.end >= r.lowerBound && $0.start <= r.upperBound }
            .sorted { $0.start < $1.start }
    }

    func step(_ dir: Int) {
        let cal = Calendar.current
        switch mode {
        case .day:   anchorDate = cal.date(byAdding: .day,   value: dir,     to: anchorDate) ?? anchorDate
        case .week:  anchorDate = cal.date(byAdding: .day,   value: 7 * dir, to: anchorDate) ?? anchorDate
        case .month: anchorDate = cal.date(byAdding: .month, value: dir,     to: anchorDate) ?? anchorDate
        }
    }

    // MARK: - Event model

    struct Event: Identifiable, Hashable {
        let id: Int
        let title: String
        let start: Date
        let end: Date           // inclusive end: actualEndDay + 1 day − 1 sec
        let rawEnd: Date        // the original parsed end date (yyyy-MM-dd)
        let color: Color
        let status: String
        let remarks: String?
        let task_id: String?

        static func from(_ s: TSScheduleItem) -> Event? {
            guard let sd = parse(s.startdate), let ed = parse(s.enddate) else { return nil }

            let endInclusive = Calendar.current
                .date(byAdding: .day, value: 1, to: ed)?
                .addingTimeInterval(-1) ?? ed

            return Event(
                id:      s.scheduleid,
                title:   s.phasename,
                start:   sd,
                end:     endInclusive,
                rawEnd:  ed,
                color:   statusColor(s.status),
                status:  s.status,
                remarks: s.remarks,
                task_id: s.task_id
            )
        }

        private static func parse(_ str: String) -> Date? {
            // Try full ISO-8601 first (handles timestamps with timezone)
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso.date(from: str) { return d }

            let iso2 = ISO8601DateFormatter()
            if let d = iso2.date(from: str) { return d }

            // Plain date: yyyy-MM-dd  — treat as local midnight
            let df = DateFormatter()
            df.dateFormat  = "yyyy-MM-dd"
            df.timeZone    = .current
            df.locale      = Locale(identifier: "en_US_POSIX")
            return df.date(from: str)
        }

        private static func statusColor(_ status: String) -> Color {
            switch status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "completed":  return Color.tsHex("#22C55E")
            case "in progress","inprogress": return Color.tsHex("#3B82F6")
            case "pending":    return Color.tsHex("#F59E0B")
            case "on hold","hold": return Color.tsHex("#EF4444")
            default:           return Color.tsHex("#8B5CF6")
            }
        }
    }
}

// MARK: - Main View

struct TaskScheduleView: View {
    let propertyId: String
    let userDetails: TSUserDetails?

    @StateObject private var vm: TSTaskScheduleVM
    @State private var navigateTo: ScheduleDTO? = nil

    init(propertyId: String, userDetails: TSUserDetails?) {
        self.propertyId  = propertyId
        self.userDetails = userDetails
        _vm = StateObject(wrappedValue: TSTaskScheduleVM(propertyId: propertyId, user: userDetails))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {

                // MARK: Mode Picker
                HStack(spacing: 10) {
                    ForEach(TSTaskScheduleVM.Mode.allCases) { m in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { vm.mode = m }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: icon(for: m))
                                Text(m.title)
                                    .font(.system(size: 14, weight: .bold))
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .frame(minWidth: 84)
                            .background(vm.mode == m ? Color.tsHex("#007BFF") : Color.tsHex("#EEEEEE"))
                            .foregroundStyle(vm.mode == m ? .white : Color.tsHex("#333333"))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding(.top, 6)

                // MARK: Navigation Header
                HStack {
                    Button { vm.step(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.tsHex("#007BFF"))
                            .padding(8)
                    }

                    Spacer()

                    Text(displayTitle(for: vm.mode, at: vm.anchorDate))
                        .font(.system(size: 16, weight: .bold))

                    Spacer()

                    Button { vm.step(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.tsHex("#007BFF"))
                            .padding(8)
                    }
                }
                .padding(.horizontal, 10)

                // MARK: Content
                Group {
                    if vm.loading {
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("Loading schedules…").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    } else if let err = vm.error {
                        VStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.red)
                            Text(err).foregroundStyle(.secondary)
                            Button {
                                Task { await vm.fetch() }
                            } label: {
                                Label("Retry", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.tsHex("#0EA5E9"))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    } else {
                        switch vm.mode {
                        case .month:
                            TSMonthGrid(
                                anchorDate: vm.anchorDate,
                                events: vm.events,
                                onTapDay: { date in
                                    vm.mode       = .day
                                    vm.anchorDate = date
                                },
                                onTapEvent: { event in
                                    navigateTo = dtoFromEvent(event)
                                }
                            )

                        case .week:
                            TSEventList(
                                range: vm.visibleRange,
                                events: vm.visibleEvents,
                                headerStyle: .weekday,
                                onTapEvent: { ev in navigateTo = dtoFromEvent(ev) }
                            )

                        case .day:
                            TSEventList(
                                range: vm.visibleRange,
                                events: vm.visibleEvents,
                                headerStyle: .dateOnly,
                                onTapEvent: { ev in navigateTo = dtoFromEvent(ev) }
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 10)
            .background(Color.tsHex("#F8F9FA"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .task { await vm.fetch() }

            // MARK: Navigation Destination — FIXED
            .navigationDestination(item: $navigateTo) { scheduleDTO in
                // Build the Schedule object expected by TaskManagementFormView
                let scheduleObj = Schedule(
                    scheduleid:  scheduleDTO.scheduleid,
                    phasename:   scheduleDTO.phasename,
                    status:      scheduleDTO.status,
                    remarks:     scheduleDTO.remarks ?? "",
                    startdate:   scheduleDTO.startdate,
                    enddate:     scheduleDTO.enddate,
                    property_id: scheduleDTO.property_id ?? propertyId,
                    task_id:     scheduleDTO.task_id
                )

                let scheduleJSON: String = {
                    guard
                        let data = try? JSONEncoder().encode(scheduleObj),
                        let str  = String(data: data, encoding: .utf8)
                    else { return "" }
                    return str
                }()

                // Navigate into the task form — pass every available user field
                TaskManagementFormView(
                    params: TaskManagementFormRouteParams(
                        propertyId:       scheduleDTO.property_id ?? propertyId,
                        schedule_id:      "\(scheduleDTO.scheduleid)",
                        schedule:         scheduleJSON,
                        fromNotification: "0",
                        first_name:       userDetails?.first_name,
                        last_name:        userDetails?.last_name,
                        email:            userDetails?.email,
                        job_title:        userDetails?.job_title,
                        employee_code:    userDetails?.employee_code,
                        phone_number:     userDetails?.phone_number,
                        projectId:        propertyId,
                        propertyName:     propertyId,
                        projectLocation:  nil
                    ),
                    onBack: { navigateTo = nil },
                    onHome: { navigateTo = nil },
                    onNavigateSection: { _, _, _, _, _ in navigateTo = nil }
                )
            }
        }
    }

    // MARK: - Helpers

    private func icon(for mode: TSTaskScheduleVM.Mode) -> String {
        switch mode {
        case .day:   return "calendar"
        case .week:  return "calendar.badge.clock"
        case .month: return "calendar"
        }
    }

    private func displayTitle(for mode: TSTaskScheduleVM.Mode, at date: Date) -> String {
        let df = DateFormatter()
        switch mode {
        case .day:
            df.dateFormat = "MMMM d, yyyy"
            return df.string(from: date)

        case .week:
            let cal        = Calendar.current
            let weekStart  = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)) ?? date
            let weekEnd    = cal.date(byAdding: .day, value: 6, to: weekStart) ?? date
            df.dateFormat  = "MMM d"
            let startStr   = df.string(from: weekStart)
            df.dateFormat  = "MMM d, yyyy"
            let endStr     = df.string(from: weekEnd)
            return "\(startStr) – \(endStr)"

        case .month:
            df.dateFormat = "MMMM yyyy"
            return df.string(from: date)
        }
    }

    /// Convert a calendar Event back into a ScheduleDTO for navigation.
    /// `ev.end` is the inclusive end (actualEnd + 1 day − 1 sec), so we
    /// subtract a day to recover the real end date before writing the DTO.
    private func dtoFromEvent(_ ev: TSTaskScheduleVM.Event) -> ScheduleDTO {
        func ymd(_ d: Date) -> String {
            let df         = DateFormatter()
            df.dateFormat  = "yyyy-MM-dd"
            df.timeZone    = .current
            df.locale      = Locale(identifier: "en_US_POSIX")
            return df.string(from: d)
        }

        return ScheduleDTO(
            scheduleid:  ev.id,
            phasename:   ev.title,
            status:      ev.status,
            remarks:     ev.remarks,
            startdate:   ymd(ev.start),
            enddate:     ymd(ev.rawEnd),   // use rawEnd — already the real end date
            property_id: propertyId,
            task_id:     ev.task_id
        )
    }
}

// MARK: - Month Grid

private struct TSMonthGrid: View {
    let anchorDate: Date
    let events: [TSTaskScheduleVM.Event]
    let onTapDay: (Date) -> Void
    let onTapEvent: (TSTaskScheduleVM.Event) -> Void

    private var monthDays: [Date] {
        let cal   = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: anchorDate)
        let first = cal.date(from: comps)!
        let range = cal.range(of: .day, in: .month, for: first)!
        return range.compactMap { day in
            cal.date(byAdding: .day, value: day - 1, to: first)
        }
    }

    private func events(on day: Date) -> [TSTaskScheduleVM.Event] {
        let cal   = Calendar.current
        let start = cal.startOfDay(for: day)
        let end   = cal.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-1)
        return events
            .filter { $0.end >= start && $0.start <= end }
            .sorted { $0.start < $1.start }
    }

    var body: some View {
        let cal              = Calendar.current
        let firstOfMonth     = cal.date(from: cal.dateComponents([.year, .month], from: anchorDate))!
        let firstWeekdayIdx  = (cal.component(.weekday, from: firstOfMonth) + 6) % 7
        let leading          = Array(repeating: Date.distantPast, count: firstWeekdayIdx)
        let displayDays      = leading + monthDays

        VStack(spacing: 8) {
            // Day-of-week headers
            HStack {
                ForEach(["Mon","Tue","Wed","Thu","Fri","Sat","Sun"], id: \.self) { s in
                    Text(s)
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7),
                spacing: 6
            ) {
                ForEach(Array(displayDays.enumerated()), id: \.offset) { _, day in
                    if day == Date.distantPast {
                        Color.clear.frame(height: 74)
                    } else {
                        let es = events(on: day)

                        Button { onTapDay(day) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(Calendar.current.component(.day, from: day))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(es.prefix(3)) { e in
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(e.color)
                                            .frame(height: 6)
                                            .onTapGesture { onTapEvent(e) }
                                    }
                                    if es.count > 3 {
                                        Text("+\(es.count - 3) more")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer(minLength: 0)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.tsHex("#E5E7EB"))
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.bottom, 8)
    }
}

// MARK: - Event List

private enum TSHeaderStyle { case weekday, dateOnly }

private struct TSEventList: View {
    let range: ClosedRange<Date>
    let events: [TSTaskScheduleVM.Event]
    let headerStyle: TSHeaderStyle
    let onTapEvent: (TSTaskScheduleVM.Event) -> Void

    private var days: [Date] {
        var out: [Date] = []
        var d = Calendar.current.startOfDay(for: range.lowerBound)
        while d <= range.upperBound {
            out.append(d)
            d = Calendar.current.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }

    private func dayEvents(_ day: Date) -> [TSTaskScheduleVM.Event] {
        let cal   = Calendar.current
        let start = cal.startOfDay(for: day)
        let end   = cal.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-1)
        return events
            .filter { $0.end >= start && $0.start <= end }
            .sorted { $0.start < $1.start }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(days, id: \.self) { day in
                    let es = dayEvents(day)

                    Section {
                        if es.isEmpty {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.white)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color.tsHex("#E5E7EB"))
                                )
                                .frame(height: 44)
                                .overlay(
                                    Text("No events")
                                        .foregroundStyle(.secondary)
                                        .font(.footnote)
                                )
                                .padding(.horizontal, 6)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(es) { ev in
                                    Button { onTapEvent(ev) } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            RoundedRectangle(cornerRadius: 4)
                                                .fill(ev.color)
                                                .frame(width: 6)

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(ev.title)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundStyle(Color.primary)

                                                Text("\(timeRange(ev)) • \(ev.status.capitalized)")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)

                                                if let r = ev.remarks,
                                                   !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                    Text(r)
                                                        .font(.footnote)
                                                        .foregroundStyle(Color.tsHex("#475569"))
                                                        .lineLimit(3)
                                                }
                                            }

                                            Spacer(minLength: 0)

                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(Color.tsHex("#CBD5E1"))
                                        }
                                        .padding(12)
                                        .background(Color.white)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .stroke(Color.tsHex("#E5E7EB"))
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 6)
                        }
                    } header: {
                        HStack {
                            Text(headerStyle == .weekday ? weekdayTitle(for: day) : dateTitle(for: day))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if !dayEvents(day).isEmpty {
                                Text("\(dayEvents(day).count) event\(dayEvents(day).count == 1 ? "" : "s")")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 6)
                    }
                }
            }
            .padding(.bottom, 12)
        }
    }

    private func weekdayTitle(for day: Date) -> String {
        let df = DateFormatter(); df.dateFormat = "EEE, MMM d"; return df.string(from: day)
    }

    private func dateTitle(for day: Date) -> String {
        let df = DateFormatter(); df.dateFormat = "MMMM d, yyyy"; return df.string(from: day)
    }

    private func timeRange(_ e: TSTaskScheduleVM.Event) -> String {
        let df = DateFormatter(); df.dateFormat = "MMM d"
        let s  = df.string(from: e.start)
        let en = df.string(from: e.rawEnd)
        return s == en ? s : "\(s) – \(en)"
    }
}

// MARK: - Color helper

extension Color {
    static func tsHex(_ hex: String, alpha: Double = 1.0) -> Color {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: s).scanHexInt64(&rgb)
        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >>  8) / 255.0
        let b = Double( rgb & 0x0000FF)         / 255.0
        return Color(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - UTC timezone helper

private extension TimeZone {
    static let utc = TimeZone(secondsFromGMT: 0)!
}

// MARK: - Preview

#Preview {
    NavigationStack {
        TaskScheduleView(
            propertyId: "DEMO_PROPERTY",
            userDetails: TSUserDetails(
                first_name:    "Alex",
                last_name:     "Doe",
                employee_code: "EMP001",
                email:         "alex@example.com",
                job_title:     "Site Engineer",
                phone_number:  "9999999999"
            )
        )
    }
}
