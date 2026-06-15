import SwiftUI

// MARK: - API Models
private struct APIEnvelope: Decodable {
    let properties: [APIProperty]?
}

private struct APIProperty: Decodable, Identifiable {
    var id: String { property_id ?? UUID().uuidString }
    let property_id: String?
    let project_id: String?
    let property_name: String?
    let project_name: String?
    let status: String?
}

// MARK: - Row VM
private struct PropertyRow: Identifiable {
    let id: String
    let propertyId: String
    let projectId: String
    let title: String
    let projectName: String
    let status: String
}

// MARK: - Service
private enum PropertiesService {
    static func fetch(for employeeCode: String) async throws -> [PropertyRow] {
        let url = URL(string: "https://prod.datso.io/employee-properties/\(employeeCode)")!
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        // The backend often returns { properties: [...] }
        let props: [APIProperty]
        if let env = try? JSONDecoder().decode(APIEnvelope.self, from: data), let arr = env.properties {
            props = arr
        } else {
            props = (try? JSONDecoder().decode([APIProperty].self, from: data)) ?? []
        }

        return props.map {
            PropertyRow(
                id: $0.property_id ?? UUID().uuidString,
                propertyId: $0.property_id ?? "",
                projectId: $0.project_id ?? "",
                title: ($0.property_name ?? "—"),
                projectName: ($0.project_name ?? "—"),
                status: ($0.status ?? "N/A")
            )
        }
    }
}

// MARK: - Status pill colors
private func statusColors(_ status: String) -> (bg: Color, fg: Color, bd: Color) {
    switch status.lowercased() {
    case "ongoing":
        return (Color(red: 0.92, green: 0.97, blue: 0.93), Color(red: 0.07, green: 0.42, blue: 0.23), Color(red: 0.07, green: 0.42, blue: 0.23))
    case "planning":
        return (Color(red: 0.91, green: 0.85, blue: 0.94), Color(red: 0.42, green: 0.20, blue: 0.51), Color(red: 0.42, green: 0.20, blue: 0.51))
    default:
        return (Color(red: 0.95, green: 0.95, blue: 0.96), Color(red: 0.18, green: 0.18, blue: 0.18), Color(red: 0.82, green: 0.83, blue: 0.83))
    }
}

// MARK: - Card (renamed to avoid conflict with PropertiesListView.PropertyCard)
private struct ChatsPropertyCard: View {
    let row: PropertyRow
    var body: some View {
        let c = statusColors(row.status)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "house")
                            .foregroundColor(Color(white: 0.23))
                        Text(row.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color(white: 0.12))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "building.2")
                            .foregroundColor(Color(white: 0.23))
                        Text(row.projectName)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(white: 0.18))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(row.status.uppercased())
                    .font(.system(size: 11, weight: .heavy))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(c.bg))
                    .overlay(Capsule().stroke(c.bd, lineWidth: 1))
                    .foregroundStyle(c.fg)
                    .fixedSize()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.90, green: 0.90, blue: 0.91)))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Search + Filter controls
private struct SearchBar: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search by property / project / project id", text: $text)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled(true)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.95, green: 0.95, blue: 0.95)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0.89, green: 0.89, blue: 0.90)))
    }
}

// MARK: - Main View
struct PropertiesChatListView: View {
    // Inputs equivalent to RN params
    let employeeCode: String
    let firstName: String
    let lastName: String
    let email: String

    // Navigation
    @Environment(\.dismiss) private var dismiss
    @State private var goToWrapper = false
    @State private var pendingNav: (propertyId: String, projectId: String, userDetailsJSON: String)?

    // Data & UI state
    @State private var all: [PropertyRow] = []
    @State private var search = ""
    @State private var isLoading = true
    @State private var isRefreshing = false
    @State private var errorMessage: String?

    // Filter (project)
    @State private var projectFilter: String = ""               // label
    @State private var allProjects: [String] = []               // for menu
    @State private var showProjectPicker = false                // optional sheet picker (iOS style)

    // Derived
    private var filtered: [PropertyRow] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = all.filter { row in
            if q.isEmpty { return true }
            let pn = row.title.lowercased()
            let pr = row.projectName.lowercased()
            let pid = row.projectId.lowercased()
            return pn.contains(q) || pr.contains(q) || pid.contains(q)
        }
        guard !projectFilter.isEmpty else { return base }
        let wanted = projectFilter.lowercased()
        return base.filter { $0.projectName.lowercased() == wanted }
    }

    // Adaptive grid (1–3 columns depending on width)
    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 320), spacing: 12)]
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(Color(white: 0.23))
                        .padding(6)
                }
                Spacer()
                Text("Property Chats")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(white: 0.12))
                Spacer()
                // “Home” placeholder – wire up as needed
                Image(systemName: "house.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color(white: 0.23))
                    .padding(6)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.white)
            .overlay(Rectangle().frame(height: 1).foregroundColor(Color(red: 0.93, green: 0.93, blue: 0.93)), alignment: .bottom)

            // Controls
            HStack(spacing: 8) {
                SearchBar(text: $search)
                Menu {
                    Button("All Projects") { projectFilter = "" }
                    Divider()
                    ForEach(allProjects, id: \.self) { p in
                        Button(p) { projectFilter = p }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                        Text(projectFilter.isEmpty ? "Filter" : projectFilter)
                            .lineLimit(1)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(white: 0.16))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0.85, green: 0.85, blue: 0.86)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white)
            .overlay(Rectangle().frame(height: 1).foregroundColor(Color(red: 0.94, green: 0.94, blue: 0.94)), alignment: .bottom)

            // Body
            if isLoading {
                VStack {
                    ProgressView()
                    Text("Loading properties…").foregroundStyle(.secondary).padding(.top, 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.97, green: 0.97, blue: 0.97))
            } else if let err = errorMessage {
                VStack(spacing: 10) {
                    Text("Failed to load").font(.headline)
                    Text(err).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.97, green: 0.97, blue: 0.97))
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(filtered) { row in
                            Button {
                                pushToWrapper(row: row)
                            } label: {
                                ChatsPropertyCard(row: row)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 12)
                }
                .background(Color(red: 0.97, green: 0.97, blue: 0.97))
                .refreshable { await refresh() }
                .overlay {
                    if filtered.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 28))
                                .foregroundStyle(.secondary)
                            Text("No properties found").font(.headline)
                            Text("Try different keywords or clear the filter.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 40)
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .task { await load() }
        .background(Color(red: 0.97, green: 0.97, blue: 0.97).ignoresSafeArea())
        .navigationDestination(isPresented: $goToWrapper) {
            if let nav = pendingNav {
                PropertyChatsWrapperView(
                    propertyId: nav.propertyId,
                    projectId: nav.projectId,
                    userDetailsEncodedJSON: nav.userDetailsJSON
                )
            }
        }
    }

    // MARK: - Helpers
    private func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await load()
    }

    private func load() async {
        guard !employeeCode.isEmpty else {
            errorMessage = "Missing employee code."
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            let rows = try await PropertiesService.fetch(for: employeeCode)
            await MainActor.run {
                self.all = rows
                self.isLoading = false
                self.errorMessage = nil
                // Build project options
                let names = Set(rows.map { $0.projectName }.filter { !$0.isEmpty })
                self.allProjects = Array(names).sorted()
                if !self.allProjects.contains(projectFilter) { projectFilter = "" }
            }
        } catch {
            await MainActor.run {
                self.isLoading = false
                self.errorMessage = (error as NSError).localizedDescription
                self.all = []
                self.allProjects = []
                self.projectFilter = ""
            }
        }
    }

    private func pushToWrapper(row: PropertyRow) {
        // Build userDetails JSON (stringified, like RN did)
        let payload: [String: String] = [
            "employee_code": employeeCode,
            "first_name": firstName,
            "last_name": lastName,
            "email": email
        ]
        let userJSON = (try? String(data: JSONSerialization.data(withJSONObject: payload, options: []), encoding: .utf8)) ?? "{}"

        pendingNav = (propertyId: row.propertyId, projectId: row.projectId, userDetailsJSON: userJSON)
        goToWrapper = true
    }
}

// MARK: - Preview
#if DEBUG
struct PropertiesChatListView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            PropertiesChatListView(
                employeeCode: "EMP_CON_003",
                firstName: "Jaswanth",
                lastName: "S",
                email: "jaswanth@example.com"
            )
        }
    }
}
#endif
