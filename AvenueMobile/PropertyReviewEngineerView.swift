import SwiftUI
import Combine

// MARK: - Models

struct PropertyTicket: Identifiable, Codable, Hashable {
    var id: String { issue_id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? UUID().uuidString }
    let issue_id: String?
    let property_id: String?
    let issue_type: String?
    let description: String?
    let status: String?
    let assigned_to_email: String?
    let reported_by_email: String?
}

struct PropertyUserDetails: Codable, Hashable {
    let email: String
    let first_name: String
    let last_name: String
    let employee_code: String
}

enum PropertyStatusFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case open = "open"
    case requestToClose = "request to close"
    case closed = "closed"

    var id: String { rawValue }

    var display: String {
        switch self {
        case .all: return "All"
        case .open: return "Open"
        case .requestToClose: return "Request to Close"
        case .closed: return "Closed"
        }
    }
}

// MARK: - ViewModel

@MainActor
final class PropertyReviewVM: ObservableObject {
    @Published var tickets: [PropertyTicket] = []
    @Published var loading = false
    @Published var searchText = ""
    @Published var statusFilter: PropertyStatusFilter = .all

    let propertyId: String

    init(propertyId: String) {
        self.propertyId = propertyId
    }

    func fetch() async {
        guard !propertyId.isEmpty else { return }

        loading = true
        defer { loading = false }

        do {
            let base = URL(string: "https://prod.datso.io")!
            let url = base
                .appendingPathComponent("tickets")
                .appendingPathComponent("property")
                .appendingPathComponent(propertyId)

            let (data, resp) = try await URLSession.shared.data(from: url)

            guard let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode([String: [PropertyTicket]].self, from: data)
            self.tickets = decoded["tickets"] ?? []
        } catch {
            self.tickets = []
            #if DEBUG
            print("Property fetch failed:", error.localizedDescription)
            #endif
        }
    }

    var counts: (total: Int, open: Int, rtc: Int, closed: Int) {
        let total = tickets.count
        let open = tickets.filter { ($0.status ?? "").lowercased() == "open" }.count
        let rtc = tickets.filter { ($0.status ?? "").lowercased() == "request to close" }.count
        let closed = tickets.filter { ($0.status ?? "").lowercased() == "closed" }.count
        return (total, open, rtc, closed)
    }

    func filteredTickets() -> [PropertyTicket] {
        var base = tickets

        if !searchText.isEmpty {
            let q = searchText.lowercased()
            base = base.filter {
                let haystack = "\($0.issue_type ?? "") \($0.description ?? "") \($0.issue_id ?? "")".lowercased()
                return haystack.contains(q)
            }
        }

        switch statusFilter {
        case .all:
            return base
        case .open:
            return base.filter { ($0.status ?? "").lowercased() == "open" }
        case .requestToClose:
            return base.filter { ($0.status ?? "").lowercased() == "request to close" }
        case .closed:
            return base.filter { ($0.status ?? "").lowercased() == "closed" }
        }
    }

    func statusColors(_ status: String?) -> (bg: Color, text: Color) {
        switch (status ?? "").lowercased() {
        case "open":
            return (Color.hex("#D1F2EB"), Color.hex("#1E8449"))
        case "closed":
            return (Color.hex("#FADBD8"), Color.hex("#C0392B"))
        case "request to close":
            return (Color.hex("#FFE8CC"), Color.hex("#FF8000"))
        default:
            return (Color.hex("#E9ECEF"), Color.hex("#6C757D"))
        }
    }
}

// MARK: - View

struct PropertyReviewEngineerView: View {
    let propertyId: String
    let projectId: String
    let userDetails: PropertyUserDetails

    @StateObject private var vm: PropertyReviewVM

    init(
        propertyId: String,
        projectId: String,
        userDetails: PropertyUserDetails
    ) {
        self.propertyId = propertyId
        self.projectId = projectId
        self.userDetails = userDetails
        _vm = StateObject(wrappedValue: PropertyReviewVM(propertyId: propertyId))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search + Filter + Add
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)

                    TextField("Search ticket, description, or ID", text: $vm.searchText)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif

                    if !vm.searchText.isEmpty {
                        Button {
                            vm.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.hex("#E2E8F0"))
                )

                Menu {
                    let c = vm.counts
                    Button("All (\(c.total))") { vm.statusFilter = .all }
                    Button("Open (\(c.open))") { vm.statusFilter = .open }
                    Button("Request to Close (\(c.rtc))") { vm.statusFilter = .requestToClose }
                    Button("Closed (\(c.closed))") { vm.statusFilter = .closed }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.hex("#E2E8F0"))
                            .frame(width: 36, height: 36)

                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .foregroundStyle(.primary)
                    }
                }

                NavigationLink {
                    PropertyRaiseIssueView(
                        incomingProjectId: projectId,
                        incomingPropertyId: propertyId,
                        reporterFullName: "\(userDetails.first_name) \(userDetails.last_name)",
                        reporterEmail: userDetails.email,
                        employeeCode: userDetails.employee_code
                    )
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.hex("#2563EB"))
                            .frame(width: 36, height: 36)

                        Image(systemName: "plus")
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Raise new ticket")
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            Group {
                if vm.loading {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading ticket details…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let list = vm.filteredTickets()

                    if list.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)

                            Text("No tickets match your filters")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.hex("#334155"))

                            Text("Try clearing search or changing the status filter.")
                                .font(.footnote)
                                .foregroundStyle(Color.hex("#64748B"))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 16)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(list) { ticket in
                                    NavigationLink {
                                        TicketDetailsView(
                                            issueId: (ticket.issue_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                            firstName: userDetails.first_name,
                                            lastName: userDetails.last_name,
                                            userEmail: userDetails.email,
                                            employeeCode: userDetails.employee_code
                                        )
                                        .navigationBarBackButtonHidden(true)
                                    } label: {
                                        TicketCard(
                                            ticket: ticket,
                                            colors: vm.statusColors(ticket.status)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .refreshable {
                            await vm.fetch()
                        }
                    }
                }
            }
        }
        .background(Color.hex("#F8FAFC"))
        .task {
            await vm.fetch()
        }
    }
}

// MARK: - Subviews

private struct TicketCard: View {
    let ticket: PropertyTicket
    let colors: (bg: Color, text: Color)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text((ticket.issue_type ?? "UNKNOWN").uppercased())
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.hex("#0F172A"))
                    .lineLimit(1)

                Spacer()

                Text((ticket.status ?? "UNKNOWN").uppercased())
                    .font(.caption.bold())
                    .foregroundStyle(colors.text)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(colors.bg, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(colors.text, lineWidth: 1)
                    )
            }

            Text(ticket.description ?? "No description provided")
                .font(.footnote)
                .foregroundStyle(Color.hex("#475569"))
                .lineLimit(3)
        }
        .padding(12)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.hex("#E2E8F0"))
        )
        .shadow(color: .black.opacity(0.05), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Legacy Detail Sheet (optional)

private struct TicketDetailSheet: View {
    let ticket: PropertyTicket
    let user: PropertyUserDetails

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ticket.issue_type?.uppercased() ?? "TICKET")
                    .font(.headline)

                Spacer()

                Text(ticket.status?.uppercased() ?? "UNKNOWN")
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.gray.opacity(0.15), in: Capsule())
            }

            Divider()

            Group {
                row("Issue ID", ticket.issue_id ?? "-")
                row("Property ID", ticket.property_id ?? "-")
                row("Assigned To", ticket.assigned_to_email ?? "Not Assigned")
                row("Reported By", ticket.reported_by_email ?? "-")
            }

            Text(ticket.description ?? "-")
                .font(.body)
                .foregroundStyle(.primary)
                .padding(.top, 6)

            Spacer()
        }
        .padding(16)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Text(value)
                .font(.subheadline)
        }
    }
}

// MARK: - Color Helper

extension Color {
    init(hex: String, alpha: Double = 1.0) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }

        var rgb: UInt64 = 0
        Scanner(string: s).scanHexInt64(&rgb)

        let r, g, b: Double
        switch s.count {
        case 6:
            r = Double((rgb & 0xFF0000) >> 16) / 255.0
            g = Double((rgb & 0x00FF00) >> 8) / 255.0
            b = Double(rgb & 0x0000FF) / 255.0
        default:
            r = 1
            g = 1
            b = 1
        }

        self = Color(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    static func hex(_ hex: String, alpha: Double = 1.0) -> Color {
        Color(hex: hex, alpha: alpha)
    }
}
