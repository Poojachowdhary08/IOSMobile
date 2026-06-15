import SwiftUI
import Combine

// MARK: - Properties Models

struct PropertyScreenRow: Identifiable, Codable, Hashable {
    let id: String
    let property_id: String
    let property_name: String
    let project_id: String?
    let type: String?
    let subtype: String?
    let status: String?
    let project_name: String?
    let project_location_city: String?
    let project_location_state: String?

    enum CodingKeys: String, CodingKey {
        case property_id
        case property_name
        case project_id
        case type
        case subtype
        case status
        case project_name
        case project_location_city
        case project_location_state
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let pid = try c.decodeIfPresent(String.self, forKey: .property_id) ?? ""
        let pname = try c.decodeIfPresent(String.self, forKey: .property_name) ?? ""

        self.id = pid.isEmpty ? UUID().uuidString : pid
        self.property_id = pid
        self.property_name = pname
        self.project_id = try c.decodeIfPresent(String.self, forKey: .project_id)
        self.type = try c.decodeIfPresent(String.self, forKey: .type)
        self.subtype = try c.decodeIfPresent(String.self, forKey: .subtype)
        self.status = try c.decodeIfPresent(String.self, forKey: .status)
        self.project_name = try c.decodeIfPresent(String.self, forKey: .project_name)
        self.project_location_city = try c.decodeIfPresent(String.self, forKey: .project_location_city)
        self.project_location_state = try c.decodeIfPresent(String.self, forKey: .project_location_state)
    }
}

enum PropertiesStatusFilter: String, CaseIterable {
    case all = "ALL"
    case planning = "PLANNING"
    case pending = "PENDING"
    case on_hold = "ON_HOLD"
    case in_progress = "IN_PROGRESS"
    case completed = "COMPLETED"

    var label: String {
        switch self {
        case .all: return "All"
        case .planning: return "Planning"
        case .pending: return "Pending"
        case .on_hold: return "On Hold"
        case .in_progress: return "In Progress"
        case .completed: return "Completed"
        }
    }
}

// MARK: - Properties Helpers

private func normalizePropertyStatus(_ value: String?) -> String {
    (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

private func propertyStatusColors(_ status: String?) -> (bg: Color, text: Color, border: Color) {
    switch normalizePropertyStatus(status) {
    case "pending":
        return (
            Color(red: 1.0, green: 0.968, blue: 0.867),
            Color(red: 0.706, green: 0.325, blue: 0.035),
            Color(red: 0.992, green: 0.902, blue: 0.541)
        )
    case "on hold", "on_hold":
        return (
            Color(red: 0.933, green: 0.949, blue: 0.969),
            Color(red: 0.216, green: 0.255, blue: 0.318),
            Color(red: 0.898, green: 0.906, blue: 0.922)
        )
    case "in progress", "in_progress", "ongoing":
        return (
            Color(red: 1.0, green: 0.941, blue: 0.851),
            Color(red: 0.706, green: 0.325, blue: 0.035),
            Color(red: 0.988, green: 0.827, blue: 0.302)
        )
    case "completed":
        return (
            Color(red: 0.875, green: 0.961, blue: 0.89),
            Color(red: 0.086, green: 0.396, blue: 0.204),
            Color(red: 0.733, green: 0.969, blue: 0.816)
        )
    case "planning":
        return (
            Color(red: 0.906, green: 0.906, blue: 1.0),
            Color(red: 0.31, green: 0.275, blue: 0.898),
            Color(red: 0.816, green: 0.808, blue: 1.0)
        )
    default:
        return (
            Color(red: 0.933, green: 0.949, blue: 0.969),
            Color(red: 0.216, green: 0.255, blue: 0.318),
            Color(red: 0.898, green: 0.906, blue: 0.922)
        )
    }
}

// MARK: - Properties API

@MainActor
final class PropertiesEmbeddedViewModel: Combine.ObservableObject {
    @Combine.Published var rows: [PropertyScreenRow] = []
    @Combine.Published var loading = false
    @Combine.Published var query = ""
    @Combine.Published var statusFilter: PropertiesStatusFilter = .all

    private let baseURL = "https://test.datso.io"

    func fetch(employeeCode: String, onCountChange: ((Int) -> Void)? = nil) async {
        guard !employeeCode.isEmpty else {
            rows = []
            onCountChange?(0)
            return
        }

        loading = true
        defer { loading = false }

        do {
            let url = URL(string: "\(baseURL)/employee-properties/\(employeeCode)")!
            let (data, response) = try await URLSession.shared.data(from: url)

            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                rows = []
                onCountChange?(0)
                return
            }

            if let decoded = try? JSONDecoder().decode([PropertyScreenRow].self, from: data) {
                rows = decoded
                onCountChange?(decoded.count)
                return
            }

            if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let possibleArrays: [[String: Any]] =
                    (obj["properties"] as? [[String: Any]])
                    ?? (obj["data"] as? [[String: Any]])
                    ?? (obj["result"] as? [[String: Any]])
                    ?? []

                if !possibleArrays.isEmpty {
                    let normalized = possibleArrays.compactMap { row -> [String: Any]? in
                        let isDeletedRaw = row["is_deleted"]
                        let isDeleted: Bool = {
                            if let b = isDeletedRaw as? Bool { return b }
                            if let i = isDeletedRaw as? Int { return i == 1 }
                            if let s = isDeletedRaw as? String { return s.lowercased() == "true" }
                            return false
                        }()
                        if isDeleted { return nil }
                        return row
                    }

                    let normalizedData = try JSONSerialization.data(withJSONObject: normalized)
                    let decoded = try JSONDecoder().decode([PropertyScreenRow].self, from: normalizedData)
                    rows = decoded
                    onCountChange?(decoded.count)
                    return
                }
            }

            rows = []
            onCountChange?(0)

        } catch {
            print("Properties fetch error:", error)
            rows = []
            onCountChange?(0)
        }
    }

    func refresh(employeeCode: String, onCountChange: ((Int) -> Void)? = nil) {
        Task {
            await fetch(employeeCode: employeeCode, onCountChange: onCountChange)
        }
    }

    var filteredRows: [PropertyScreenRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let searched = rows.filter { row in
            if needle.isEmpty { return true }

            let haystack = [
                row.property_name,
                row.property_id,
                row.type ?? "",
                row.subtype ?? "",
                row.status ?? "",
                row.project_name ?? "",
                row.project_location_city ?? "",
                row.project_location_state ?? ""
            ]
            .joined(separator: " ")
            .lowercased()

            return haystack.contains(needle)
        }

        if statusFilter == .all {
            return searched
        }

        return searched.filter {
            normalizePropertyStatus($0.status) == normalizePropertyStatus(statusFilter.rawValue)
        }
    }
}

// MARK: - Embedded Properties Card

struct PropertyEmbeddedCardView: View {
    let item: PropertyScreenRow

    private var subtitle: String {
        [item.subtype, item.type]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " • ")
    }

    var body: some View {
        let colors = propertyStatusColors(item.status)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text(item.property_name.isEmpty ? item.property_id : item.property_name)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .lineLimit(1)

                Spacer()

                Text((item.status ?? "PLANNING").uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(colors.text)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                    .background(colors.bg)
                    .overlay(
                        Capsule()
                            .stroke(colors.border, lineWidth: 1.2)
                    )
                    .clipShape(Capsule())
            }

            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
                    .lineLimit(1)
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(red: 238/255, green: 240/255, blue: 243/255), lineWidth: 1)
        )
    }
}

// MARK: - Embedded Properties View

struct PropertiesEmbeddedView: View {
    let employee: Employee?
    let online: Bool
    let refreshKey: Int
    let onCountChange: (Int) -> Void

    @StateObject private var vm = PropertiesEmbeddedViewModel()
    @State private var filterOpen = false

    private var employeeCode: String {
        employee?.employee_code ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView

            if vm.loading {
                loadingStateView
            } else {
                listStateView
            }
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: 4)
        .sheet(isPresented: $filterOpen) {
            filterSheet
        }
        .task {
            await vm.fetch(employeeCode: employeeCode, onCountChange: onCountChange)
        }
        .onChange(of: refreshKey) { _, _ in
            Task {
                await vm.fetch(employeeCode: employeeCode, onCountChange: onCountChange)
            }
        }
    }

    // MARK: - Subviews split to help type checker

    private var loadingStateView: some View {
        VStack(spacing: 8) {
            ProgressView()
            Text(online ? "Loading properties…" : "Loading offline cache…")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    @ViewBuilder
    private var listStateView: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if vm.filteredRows.isEmpty {
                    emptyStateView
                } else {
                    ForEach(vm.filteredRows) { item in
                        NavigationLink {
                            makeDestination(for: item)
                        } label: {
                            PropertyEmbeddedCardView(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.top, 10)
        }
        .refreshable {
            await vm.fetch(employeeCode: employeeCode, onCountChange: onCountChange)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 6) {
            Text("No properties found")
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))

            Text("Try a different search.")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity)
    }

    // Build destination explicitly to reduce inference
    @ViewBuilder
    private func makeDestination(for item: PropertyScreenRow) -> some View {
        let payload: [String: String] = [
            "employee_code": employee?.employee_code ?? "",
            "first_name": employee?.first_name ?? "",
            "last_name": employee?.last_name ?? "",
            "job_title": employee?.job_title ?? "",
            "email": employee?.email ?? "",
            "phone_number": employee?.phone_number ?? ""
        ]

        let userDetailsJSON: String = {
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "{}"
        }()

        let location = [item.project_location_city, item.project_location_state]
            .compactMap { $0 }
            .joined(separator: ", ")

        // PropertyHubView initialSection is an Int, not a Binding.
        PropertyHubView(
            propertyId: item.property_id,
            projectId: item.project_id ?? "",
            propertyName: item.property_name,
            projectLocation: location,
            userDetailsJSON: userDetailsJSON,
            initialSection: 2
        )
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Properties")
                        .font(.system(size: 15, weight: .black))
                        .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))

                    Text("\(online ? "Online" : "Offline") • \(vm.rows.count) assigned")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
                }

                Spacer()

                Button {
                    filterOpen = true
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white)
                            .frame(width: 38, height: 38)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color(red: 238/255, green: 240/255, blue: 243/255), lineWidth: 1)
                            )

                        Image(systemName: "line.3.horizontal.decrease")
                            .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(Color(red: 156/255, green: 163/255, blue: 175/255))

                TextField("Search properties", text: $vm.query)
                    .font(.system(size: 14))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if !vm.query.isEmpty {
                    Button {
                        vm.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Color(red: 203/255, green: 213/255, blue: 225/255))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color(red: 238/255, green: 240/255, blue: 243/255), lineWidth: 1)
            )
        }
    }

    private var filterSheet: some View {
        VStack(spacing: 0) {
            ForEach(PropertiesStatusFilter.allCases, id: \.self) { option in
                Button {
                    vm.statusFilter = option
                    filterOpen = false
                } label: {
                    Text(option.label)
                        .font(.system(size: 12, weight: vm.statusFilter == option ? .black : .medium))
                        .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }

                if option != PropertiesStatusFilter.allCases.last {
                    Divider()
                }
            }

            Button {
                filterOpen = false
            } label: {
                Text("Cancel")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .padding(.top, 8)
        }
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
    }
}
