import SwiftUI
import Combine

// MARK: - Shared types

enum MPType: String {
    case contractor = "CONTRACTOR"
    case labor = "LABOR"
}

struct MPLabor: Identifiable, Hashable {
    let id: String
    let name: String
    let number: String
    let status: String
    let workType: String
    let paymentType: String
    let contractorId: String?
    let type: MPType = .labor
}

struct MPContractor: Identifiable, Hashable {
    let id: String
    let name: String
    let number: String
    let workType: String
    let status: String
    let verified: String
    let type: MPType = .contractor
    let labors: [MPLabor]
}

enum MPStatusFilter: String, CaseIterable, Identifiable {
    var id: String { rawValue }
    case all = "All"
    case active = "Active"
    case inactive = "Inactive"
}

// MARK: - ViewModel

@MainActor
final class ManPowerListVM: ObservableObject {
    @Published var isLoading = true
    @Published var isRefreshing = false
    @Published var contractors: [MPContractor] = []

    @Published var searchQuery: String = ""
    @Published var statusFilter: MPStatusFilter = .all

    // expanded state per contractor id
    @Published var expanded: Set<String> = []

    func fetch() async {
        do {
            isLoading = true
            let url = URL(string: "https://prod.datso.io/labors-contractors")!
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 500 < 300 else {
                isLoading = false
                contractors = []
                return
            }
            let raw = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
            self.contractors = raw.compactMap(Self.mapContractor)
            self.expanded.removeAll()
            self.isLoading = false
        } catch {
            self.isLoading = false
            self.contractors = []
        }
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await fetch()
    }

    // Filter + Search
    var filtered: [MPContractor] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let statusFiltered = contractors.filter { c in
            switch statusFilter {
            case .all: return true
            case .active: return c.status.lowercased() == "active"
            case .inactive: return c.status.lowercased() == "inactive"
            }
        }

        guard !q.isEmpty else { return statusFiltered }

        return statusFiltered.filter { c in
            let cHit =
                c.name.lowercased().contains(q) ||
                c.number.lowercased().contains(q) ||
                c.status.lowercased().contains(q) ||
                c.workType.lowercased().contains(q)

            let lHit = c.labors.contains { l in l.name.lowercased().contains(q) }

            return cHit || lHit
        }
    }

    // Auto-expand contractors when search matches any labor in them
    func autoExpandForSearch() {
        guard !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let q = searchQuery.lowercased()
        var toAdd = Set<String>()
        for c in contractors {
            if c.labors.contains(where: { $0.name.lowercased().contains(q) }) {
                toAdd.insert(c.id)
            }
        }
        expanded.formUnion(toAdd)
    }

    func toggleExpand(_ contractorId: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85, blendDuration: 0.1)) {
            if expanded.contains(contractorId) { expanded.remove(contractorId) }
            else { expanded.insert(contractorId) }
        }
    }

    // MARK: Mapping helpers

    static func mapContractor(_ d: [String: Any]) -> MPContractor? {
        // Backend used to send _id; normalize common keys too:
        let idAny = d["_id"] ?? d["id"]
        let nameAny = d["name"]
        guard let idAny, let nameAny else { return nil }
        let id = String(describing: idAny)
        let name = String(describing: nameAny)
        let number = String(describing: d["number"] ?? "")
        let workType = String(describing: d["work_type"] ?? "")
        let status = String(describing: d["status"] ?? "")
        let verified = String(describing: d["verified"] ?? "")
        let laborsRaw = (d["labors"] as? [[String: Any]]) ?? []
        let labors = laborsRaw.compactMap(mapLabor)
        return MPContractor(id: id, name: name, number: number, workType: workType, status: status, verified: verified, labors: labors)
    }

    static func mapLabor(_ d: [String: Any]) -> MPLabor? {
        let idAny = d["_id"] ?? d["id"]
        let nameAny = d["name"]
        guard let idAny, let nameAny else { return nil }
        let id = String(describing: idAny)
        let name = String(describing: nameAny)
        let number = String(describing: d["number"] ?? "")
        let status = String(describing: d["status"] ?? "")
        let workType = String(describing: d["work_type"] ?? "")
        let paymentType = String(describing: d["payment_type"] ?? "")
        let contractorId = d["contractor_id"].map { String(describing: $0) }
        return MPLabor(id: id, name: name, number: number, status: status, workType: workType, paymentType: paymentType, contractorId: contractorId)
    }
}

// MARK: - Compat modifiers

private struct TextInputCompatibility: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 15.0, *) {
            content
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
        } else {
            content
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
        #else
        content
        #endif
    }
}

// MARK: - View

struct ManPowerListView: View {
    @StateObject private var vm = ManPowerListVM()

    // 1) Add engineerCode so we can open ManPowerView directly
    let engineerCode: String
    // Keep optional callback if parent wants to listen too (not required)
    let onAdd: (() -> Void)?

    // 2) Local navigation state to present the form
    @State private var showForm = false

    @Environment(\.dismiss) private var dismiss

    // 3) Init
    init(engineerCode: String, onAdd: (() -> Void)? = nil) {
        self.engineerCode = engineerCode
        self.onAdd = onAdd
    }

    // grid columns: <620 => 1, <980 => 2, else 3
    private func columns(for width: CGFloat) -> [GridItem] {
        let count: Int = (width < 620) ? 1 : (width < 980 ? 2 : 3)
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(mp_hex: "#F7F7F8").ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar

                    controlsBar

                    if vm.isLoading {
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("Loading manpower…").foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        GeometryReader { geo in
                            ScrollView {
                                LazyVGrid(columns: columns(for: geo.size.width), spacing: 12) {
                                    if vm.filtered.isEmpty {
                                        EmptyState()
                                            .frame(maxWidth: .infinity, minHeight: 200)
                                    } else {
                                        ForEach(vm.filtered) { contractor in
                                            NavigationLink {
                                                ManPowerListDetailsView(workerId: contractor.id)
                                            } label: {
                                                ContractorCard(
                                                    contractor: contractor,
                                                    isExpanded: vm.expanded.contains(contractor.id),
                                                    statusColors: statusColors(for: contractor.status),
                                                    onChevronTap: { vm.toggleExpand(contractor.id) }
                                                )
                                            }
                                            .buttonStyle(.plain)

                                            if vm.expanded.contains(contractor.id) {
                                                ForEach(contractor.labors) { labor in
                                                    NavigationLink {
                                                        ManPowerListDetailsView(workerId: labor.id)
                                                    } label: {
                                                        LaborCard(
                                                            labor: labor,
                                                            statusColors: statusColors(for: labor.status)
                                                        )
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 12)
                            }
                            .refreshable { await vm.refresh() }
                        }
                    }
                }
            }
            .task { await vm.fetch() }
            .navigationBarBackButtonHidden(true)
            // 4) Chain destination to show ManPowerView when Add is tapped
            .navigationDestination(isPresented: $showForm) {
                ManPowerView(engineerCode: engineerCode)
                    .navigationBarBackButtonHidden(true)
            }
        }
        .onChange(of: vm.searchQuery) { _ in vm.autoExpandForSearch() }
    }

    // MARK: Bars

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.black)
            }

            Spacer()

            Text("Man Power")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.black)

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "house.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.black)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white)
        .overlay(
            Rectangle()
                .fill(Color(mp_hex: "#ECECEC"))
                .frame(height: 1)
                .frame(maxHeight: .infinity, alignment: .bottom),
            alignment: .bottom
        )
    }

    private var controlsBar: some View {
        GeometryReader { geo in
            let total = geo.size.width
            HStack(spacing: 8) {
                // 70% Search
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(Color(mp_hex: "#3A3A3C"))
                    TextField("Search by contractor/labor/work type", text: $vm.searchQuery)
                        .modifier(TextInputCompatibility())
                    if !vm.searchQuery.isEmpty {
                        Button { vm.searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(Color(mp_hex: "#3A3A3C"))
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(mp_hex: "#F1F1F3"))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(mp_hex: "#E3E3E6")))
                .cornerRadius(10)
                .frame(width: total * 0.70)

                // 15% Status filter
                Menu {
                    Picker("Status", selection: $vm.statusFilter) {
                        ForEach(MPStatusFilter.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                } label: {
                    Capsule()
                        .stroke(Color(mp_hex: "#D8D8DB"))
                        .background(Capsule().fill(Color.white))
                        .overlay(
                            HStack(spacing: 6) {
                                Image(systemName: "slider.horizontal.3")
                                Text(vm.statusFilter.rawValue)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .foregroundColor(Color(mp_hex: "#2A2A2E"))
                            .padding(.horizontal, 10)
                        )
                }
                .frame(width: total * 0.15, height: 36)

                // 15% Add
                Button {
                    // trigger self-contained navigation
                    showForm = true
                    // also notify parent if they provided a callback
                    onAdd?()
                } label: {
                    Capsule()
                        .stroke(Color(mp_hex: "#D8D8DB"))
                        .background(Capsule().fill(Color(mp_hex: "#FAFAFB")))
                        .overlay(
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                Text("Add")
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .foregroundColor(Color(mp_hex: "#5a5a5c"))
                            .padding(.horizontal, 10)
                        )
                }
                .frame(width: total * 0.15, height: 36)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white)
            .overlay(Rectangle().fill(Color(mp_hex: "#EFEFEF")).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom), alignment: .bottom)
        }
        .frame(height: 56) // enough to contain the controls and padding
    }

    // MARK: Cards

    private func statusColors(for status: String) -> (bg: Color, border: Color, text: Color) {
        switch status.lowercased() {
        case "active":
            return (Color(mp_hex: "#EAF6EE"), Color(mp_hex: "#136A3A"), Color(mp_hex: "#136A3A"))
        case "inactive":
            return (Color(mp_hex: "#FCEBEC"), Color(mp_hex: "#8E1B1B"), Color(mp_hex: "#8E1B1B"))
        default:
            return (Color(mp_hex: "#F1F2F4"), Color(mp_hex: "#2E2E2E"), Color(mp_hex: "#2E2E2E"))
        }
    }

    private struct ContractorCard: View {
        let contractor: MPContractor
        let isExpanded: Bool
        let statusColors: (bg: Color, border: Color, text: Color)
        let onChevronTap: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "briefcase")
                            .foregroundColor(Color(mp_hex: "#3A3A3C"))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contractor.name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Color(mp_hex: "#1D1D1F"))
                                .lineLimit(1)
                            Text("CONTRACTOR | \(contractor.id)")
                                .font(.system(size: 12))
                                .foregroundColor(Color(mp_hex: "#6A6A6D"))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if contractor.labors.isEmpty {
                        // Just show status badge, no chevron or tap when no children
                        HStack(spacing: 6) {
                            Text(contractor.status.uppercased())
                                .font(.system(size: 11, weight: .heavy))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(statusColors.bg))
                        .overlay(Capsule().stroke(statusColors.border))
                        .foregroundColor(statusColors.text)
                    } else {
                        Button(action: onChevronTap) {
                            HStack(spacing: 6) {
                                Text(contractor.status.uppercased())
                                    .font(.system(size: 11, weight: .heavy))
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(statusColors.bg))
                            .overlay(Capsule().stroke(statusColors.border))
                            .foregroundColor(statusColors.text)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "hammer")
                        .foregroundColor(Color(mp_hex: "#3A3A3C"))
                    Text(contractor.workType.isEmpty ? "—" : contractor.workType)
                        .foregroundColor(Color(mp_hex: "#2C2C2E"))
                        .font(.system(size: 13))
                        .lineLimit(1)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color(mp_hex: "#E6E6E8"))
                    )
                    .shadow(color: .black.opacity(0.06), radius: 6, x: 0, y: 2)
            )
        }
    }

    private struct LaborCard: View {
        let labor: MPLabor
        let statusColors: (bg: Color, border: Color, text: Color)
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "person")
                            .foregroundColor(Color(mp_hex: "#3A3A3C"))
                        Text(labor.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(mp_hex: "#1D1D1F"))
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Text(labor.status.uppercased())
                            .font(.system(size: 11, weight: .heavy))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(statusColors.bg))
                    .overlay(Capsule().stroke(statusColors.border))
                    .foregroundColor(statusColors.text)
                }

                HStack(spacing: 6) {
                    Image(systemName: "hammer")
                        .foregroundColor(Color(mp_hex: "#3A3A3C"))
                    Text(labor.workType.isEmpty ? "—" : labor.workType)
                        .foregroundColor(Color(mp_hex: "#2C2C2E"))
                        .font(.system(size: 13))
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Image(systemName: "creditcard")
                        .foregroundColor(Color(mp_hex: "#3A3A3C"))
                    Text("LABOR | \(labor.id)")
                        .foregroundColor(Color(mp_hex: "#2C2C2E"))
                        .font(.system(size: 13))
                        .lineLimit(1)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(mp_hex: "#FAFAFB"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color(mp_hex: "#EAEAEA"))
                    )
                    .shadow(color: .black.opacity(0.04), radius: 5, x: 0, y: 1)
            )
            .padding(.leading, 16)
        }
    }

    private struct EmptyState: View {
        var body: some View {
            VStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28))
                    .foregroundColor(Color(mp_hex: "#3A3A3C"))
                Text("No results")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(mp_hex: "#2C2C2E"))
                Text("Try a different keyword or clear the filters.")
                    .font(.system(size: 12))
                    .foregroundColor(Color(mp_hex: "#6B6B6E"))
            }
            .padding(.vertical, 40)
        }
    }
}

// MARK: - Small helper

fileprivate extension Color {
    init(mp_hex: String) {
        let hex = mp_hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 8: (a,r,g,b) = ((int & 0xff000000) >> 24,(int & 0x00ff0000) >> 16,(int & 0x0000ff00) >> 8,int & 0x000000ff)
        case 6: (a,r,g,b) = (255,(int & 0xff0000) >> 16,(int & 0x00ff00) >> 8,int & 0x0000ff)
        default: (a,r,g,b) = (255,0,0,0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
}

// MARK: - Previews

#Preview("ManPowerListView • Mock") {
    NavigationStack {
        let vm = ManPowerListVM()
        // Inject mock data synchronously for preview
        vm.isLoading = false
        vm.contractors = [
            MPContractor(
                id: "C001",
                name: "ABC Constructions",
                number: "9876543210",
                workType: "Masonry",
                status: "Active",
                verified: "Yes",
                labors: [
                    MPLabor(id: "L101", name: "Ravi Kumar", number: "9000000001", status: "Active", workType: "Masonry", paymentType: "Daily", contractorId: "C001"),
                    MPLabor(id: "L102", name: "Suresh", number: "9000000002", status: "Inactive", workType: "Helper", paymentType: "Hourly", contractorId: "C001")
                ]
            ),
            MPContractor(
                id: "C002",
                name: "XYZ Infra",
                number: "9876500000",
                workType: "Painting",
                status: "Inactive",
                verified: "No",
                labors: [
                    MPLabor(id: "L201", name: "Kiran", number: "9000000011", status: "Active", workType: "Painter", paymentType: "Daily", contractorId: "C002")
                ]
            ),
            // Contractor with no labors to preview hidden chevron
            MPContractor(
                id: "C003",
                name: "Solo Contractor",
                number: "9876500011",
                workType: "Welding",
                status: "Active",
                verified: "Yes",
                labors: []
            )
        ]
        return ManPowerListView(engineerCode: "EMP_CON_003")
            .environmentObject(vm) // not used directly, but keeps preview consistent
    }
}
