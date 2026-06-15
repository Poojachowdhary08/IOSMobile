import SwiftUI

#if os(iOS)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

// MARK: - Cross-platform colors
private extension Color {
    static var appBG: Color {
        #if os(iOS)
        Color(UIColor.systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
    static var cardBG: Color {
        #if os(iOS)
        Color(UIColor.secondarySystemBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

// MARK: - API models

private struct TicketEnvelope: Decodable {
    let tickets: [APITicket]?
}

private struct APITicket: Decodable {
    struct Assignee: Decodable {
        let assigned_to_employee_name: String?
        let employee_code: String?
    }

    let issue_id: String?
    let issue_type: String?
    let description: String?
    let status: String?
    let assigned_to: [Assignee]?
    let reported_by_employee_name: String?
    let reported_by_email: String?
    let reported_by_employee_code: String?
    let property_id: String?
    let approximate_date: String?
}

// MARK: - View model row

private struct TicketRow: Identifiable, Hashable {
    var id: String { ticketid }

    let ticketid: String
    let title: String
    let description: String
    let status: String
    let assignedToNames: String
    let assignedToCodes: [String]
    let reportedBy: String
    let reportedByCode: String
    let propertyId: String
    let approximateDateISO: String?

    // Helpers
    var approxDate: Date? {
        guard let s = approximateDateISO, !s.isEmpty else { return nil }
        // Accept "YYYY-MM-DD" or ISO timestamp
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .iso8601)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.date(from: s)
    }
}

// MARK: - Filters

private enum PeopleFilter: String, CaseIterable {
    case all = "All"
    case reportedByMe = "Reported By Me"
    case assignedToMe = "Assigned To Me"
}

private enum StatusFilter: String, CaseIterable, Identifiable {
    var id: String { rawValue }
    case all = "All"
    case open = "Open"
    case requestToClose = "Request to close"
    case closed = "Closed"
    case reopen = "Reopen"

    var apiMatch: String? {
        switch self {
        case .all: return nil
        default: return rawValue.lowercased()
        }
    }
}

// MARK: - Networking

private enum TicketService {
    static func fetchAll() async throws -> [TicketRow] {
        let base = URL(string: "https://prod.datso.io")!
        let url = base.appendingPathComponent("tickets").appendingPathComponent("all")
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let env = try JSONDecoder().decode(TicketEnvelope.self, from: data)
        let items = env.tickets ?? []

        return items.compactMap { t in
            let id = String(t.issue_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Filter out empty IDs to avoid broken navigation
            guard !id.isEmpty else { return nil }
            let names = (t.assigned_to ?? []).compactMap { $0.assigned_to_employee_name }.joined(separator: ", ")
            let codes = (t.assigned_to ?? []).compactMap { $0.employee_code }
            return TicketRow(
                ticketid: id,
                title: (t.issue_type ?? "").isEmpty ? "Untitled" : t.issue_type!,
                description: t.description ?? "",
                status: (t.status ?? "").lowercased(), // normalized for match
                assignedToNames: names.isEmpty ? "Not Assigned" : names,
                assignedToCodes: codes,
                reportedBy: (t.reported_by_employee_name ?? t.reported_by_email ?? "Unknown"),
                reportedByCode: t.reported_by_employee_code ?? "",
                propertyId: String(t.property_id ?? ""),
                approximateDateISO: t.approximate_date
            )
        }
    }
}

// MARK: - UI bits

private struct TicketSearchField: View {
    @Binding var text: String
    var placeholder: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled(true)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.cardBG))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
    }
}

private func statusColors(for status: String) -> (bg: Color, fg: Color, stroke: Color) {
    switch status.lowercased() {
    case "open":             return (Color(appHex: "#EAF6EE"), Color(appHex: "#136A3A"), Color(appHex: "#136A3A").opacity(0.35))
    case "closed":           return (Color(appHex: "#FCEBEC"), Color(appHex: "#8E1B1B"), Color(appHex: "#8E1B1B").opacity(0.35))
    case "request to close": return (Color(appHex: "#FFF2E6"), Color(appHex: "#B05A18"), Color(appHex: "#B05A18").opacity(0.35))
    case "reopen":           return (Color(appHex: "#FFF9DB"), Color(appHex: "#7A6907"), Color(appHex: "#7A6907").opacity(0.35))
    default:                 return (Color(appHex: "#F1F2F4"), Color(appHex: "#2E2E2E"), Color.black.opacity(0.15))
    }
}

// MARK: - Card

private struct TicketCard: View {
    let row: TicketRow

    var body: some View {
        let sc = statusColors(for: row.status)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "ticket")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.7))
                        Text(row.ticketid)
                            .font(.headline.weight(.bold))
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet.circle")
                            .foregroundStyle(.secondary)
                        Text(row.title).lineLimit(1)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    if !row.propertyId.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "house")
                                .foregroundStyle(.secondary)
                            Text("Property: \(row.propertyId)")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    if !row.assignedToNames.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "person.2")
                                .foregroundStyle(.secondary)
                            Text("Assigned: \(row.assignedToNames)")
                                .lineLimit(1)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    if showScheduleChip {
                        let (label, color) = scheduleInfo
                        Text(label)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(Capsule().stroke(color))
                            .foregroundStyle(color)
                            .background(Capsule().fill(color.opacity(0.08)))
                            .fixedSize()
                    }
                }
                Spacer(minLength: 8)
                Text(row.status.uppercased())
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(sc.bg))
                    .overlay(Capsule().stroke(sc.stroke))
                    .foregroundStyle(sc.fg)
                    .fixedSize()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.black.opacity(0.07)))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 3)
    }

    private var showScheduleChip: Bool {
        row.status.lowercased() == "open" && row.approxDate != nil
    }
    private var scheduleInfo: (String, Color) {
        guard let d = row.approxDate else { return ("", .clear) }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let target = cal.startOfDay(for: d)
        let delayed = target < today
        return delayed ? ("Delayed", Color(appHex: "#8E1B1B")) : ("On Track", Color(appHex: "#136A3A"))
    }
}

// MARK: - Identifiable wrapper for navigation

private struct SelectedTicket: Identifiable, Hashable {
    let id: String
}

// MARK: - Screen

struct ReviewEngineerView: View {
    // Inputs
    let employeeCode: String
    let firstName: String
    let lastName: String
    let email: String
    let onBack: (() -> Void)?
    let onHome: (() -> Void)?
    let onRaiseIssue: (() -> Void)?   // optional route to raise issue

    // State
    @Environment(\.dismiss) private var dismiss

    @State private var all: [TicketRow] = []
    @State private var search = ""
    @State private var peopleFilter: PeopleFilter = .all
    @State private var statusFilter: StatusFilter = .all
    @State private var isLoading = false

    // Navigation to TicketDetails (value-based)
    @State private var selectedTicket: SelectedTicket? = nil

    // Layout
    @State private var columns: [GridItem] = [GridItem(.flexible())]

    private func updateColumns(for width: CGFloat) {
        if width < 620 { columns = [GridItem(.flexible())] }
        else if width < 980 { columns = [GridItem(.flexible()), GridItem(.flexible())] }
        else { columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())] }
    }

    // Filtering
    private var relevantToUser: [TicketRow] {
        all.filter { $0.reportedByCode == employeeCode || $0.assignedToCodes.contains(employeeCode) }
    }

    private var filteredByPeople: [TicketRow] {
        switch peopleFilter {
        case .all: return relevantToUser
        case .reportedByMe: return relevantToUser.filter { $0.reportedByCode == employeeCode }
        case .assignedToMe: return relevantToUser.filter { $0.assignedToCodes.contains(employeeCode) }
        }
    }

    private var searched: [TicketRow] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return filteredByPeople }
        return filteredByPeople.filter { row in
            [row.ticketid, row.title, row.description, row.propertyId, row.assignedToNames]
                .map { $0.lowercased() }
                .contains { $0.contains(q) }
        }
    }

    private var finalData: [TicketRow] {
        guard let want = statusFilter.apiMatch else { return searched }
        return searched.filter { $0.status.lowercased() == want }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            VStack(spacing: 0) {
                header
                controls
                if isLoading {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading tickets…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if finalData.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                        Text("No tickets found").font(.headline)
                        Text("Try different keywords or adjust filters.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(finalData) { row in
                                Button {
                                    // Only navigate if id is non-empty
                                    let trimmed = row.ticketid.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty else { return }
                                    selectedTicket = SelectedTicket(id: trimmed)
                                } label: {
                                    TicketCard(row: row)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                    }
                    .refreshable { await load() }
                }
            }
            .background(Color.appBG.ignoresSafeArea())
            .onAppear { updateColumns(for: width) }
            .task { await load() }
        }
        .navigationBarBackButtonHidden(true)
        // Value-based navigation destination (Identifiable wrapper)
        .navigationDestination(item: $selectedTicket) { selection in
            TicketDetailsView(
                issueId: selection.id,
                firstName: firstName,
                lastName: lastName,
                userEmail: email,
                employeeCode: employeeCode
            )
            .navigationBarBackButtonHidden(true)
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack {
            Button {
                if let onBack { onBack() } else { dismiss() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title2)
                    .foregroundStyle(.black)
            }
            Spacer()
            Text("Ticket List").font(.title3).fontWeight(.bold)
            Spacer()
            Button { onHome?() } label: {
                Image(systemName: "house.fill")
                    .font(.title2)
                    .foregroundStyle(.black)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            TicketSearchField(text: $search, placeholder: "Search by ID / title / description / property")

            // Icon-only people filter (black)
            Menu {
                Picker("People", selection: $peopleFilter) {
                    ForEach(PeopleFilter.allCases, id: \.self) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
            } label: {
                iconChip("person.circle")
            }

            // Icon-only status filter (black)
            Menu {
                Picker("Status", selection: $statusFilter) {
                    ForEach(StatusFilter.allCases) { s in
                        Text(s.rawValue.uppercased()).tag(s)
                    }
                }
            } label: {
                iconChip("line.3.horizontal.decrease.circle")
            }

            // Raise issue — use callback if provided; else push RaiseIssueView
            if let onRaiseIssue {
                Button { onRaiseIssue() } label: { iconChip("plus") }
            } else {
                NavigationLink {
                    RaiseIssueView(
                        firstName: firstName,
                        lastName: lastName,
                        email: email,
                        employeeCode: employeeCode
                    )
                    .navigationBarBackButtonHidden(true)
                } label: {
                    iconChip("plus")
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }

    private func iconChip(_ system: String) -> some View {
        Image(systemName: system)
            .font(.title3)
            .foregroundStyle(.black)
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
            .shadow(color: Color.black.opacity(0.06), radius: 4, x: 0, y: 2)
            .contentShape(Rectangle())
    }

    // MARK: - Load
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let rows = try await TicketService.fetchAll()
            all = rows
        } catch {
            all = []
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        ReviewEngineerView(
            employeeCode: "EMP_CON_003",
            firstName: "Jaswanth",
            lastName: "S",
            email: "jaswanth@example.com",
            onBack: nil,
            onHome: nil,
            onRaiseIssue: nil
        )
    }
}

// MARK: - Small hex color helper for this file only
fileprivate extension Color {
    init(appHex hex: String) {
        var hex = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self = Color(red: r, green: g, blue: b)
    }
}
