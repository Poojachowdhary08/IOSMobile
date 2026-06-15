import SwiftUI

// MARK: - Models

struct InventoryRequestHeader: Identifiable, Hashable, Decodable {
    var id: String { String(request_id) }

    let request_id: String
    let engineer_id: String?
    let project_name: String?
    let property_name: String?
    let canonical_project_name: String?
    let canonical_property_name: String?
    let deli_date: String?
    let created_at: String?
    let updated_at: String?
    let engineer_name: String?
    let status: String?
    let master_status: String?
    let item_name: String?
    let property_id: String?
    let project_id: String?

    var statusLower: String {
        (master_status ?? status ?? "").lowercased()
    }

    var statusUpper: String {
        (master_status ?? status ?? "").uppercased()
    }
}

struct RequestsEnvelope: Decodable {
    let success: Bool?
    let requests: [InventoryRequestHeader]?
    let has_more: Bool?
}

struct PropertyProjectEnvelope: Decodable {
    let properties: [PropertyProjectOption]?
}

struct PropertyProjectOption: Identifiable, Hashable, Decodable {
    var id: String { key }

    let key: String
    let label: String
    let property_name: String?
    let project_name: String?
    let project_id: String?
}

struct RawPropertyProject: Decodable {
    let property_id: String?
    let property_key: String?
    let key: String?
    let property_name: String?
    let project_name: String?
    let project_id: String?
    let project_key: String?
}

struct DateSection: Identifiable, Hashable {
    let id: String
    let title: String
    let sortKey: String
    let items: [InventoryRequestHeader]
}

// MARK: - API

enum RequestsAPI {
    static let base = URL(string: "https://test.datso.io")!

    static func fetchRequests(
        limit: Int,
        offset: Int,
        search: String,
        status: String,
        property: String
    ) async throws -> (rows: [InventoryRequestHeader], hasMore: Bool) {
        var comps = URLComponents(url: base.appendingPathComponent("all-requests"), resolvingAgainstBaseURL: false)!
        var q: [URLQueryItem] = [
            .init(name: "limit", value: String(limit)),
            .init(name: "offset", value: String(offset)),
            .init(name: "parent_only", value: "true")
        ]

        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            q.append(.init(name: "search", value: search))
        }
        if !status.isEmpty {
            q.append(.init(name: "status", value: status.uppercased()))
        }
        if !property.isEmpty {
            q.append(.init(name: "property", value: property))
        }

        comps.queryItems = q

        guard let url = comps.url else { throw URLError(.badURL) }
        let (data, resp) = try await URLSession.shared.data(from: url)

        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        if let env = try? JSONDecoder().decode(RequestsEnvelope.self, from: data) {
            return (env.requests ?? [], env.has_more ?? ((env.requests ?? []).count >= limit))
        }

        if let arr = try? JSONDecoder().decode([InventoryRequestHeader].self, from: data) {
            return (arr, arr.count >= limit)
        }

        return ([], false)
    }

    static func fetchProperties() async throws -> [PropertyProjectOption] {
        let url = base.appendingPathComponent("properties-and-projects")
        let (data, resp) = try await URLSession.shared.data(from: url)

        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        if let env = try? JSONDecoder().decode(PropertyProjectEnvelope.self, from: data),
           let props = env.properties {
            return props
        }

        struct Wrapper: Decodable {
            let properties: [RawPropertyProject]?
        }

        let wrapper = try? JSONDecoder().decode(Wrapper.self, from: data)
        let raw = wrapper?.properties ?? []

        let mapped = raw.compactMap { p -> PropertyProjectOption? in
            let propertyId = (p.property_id ?? p.property_key ?? p.key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let propertyName = (p.property_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let projectName = (p.project_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let projectId = (p.project_id ?? p.project_key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            guard !propertyId.isEmpty else { return nil }

            let label = projectName.isEmpty
                ? (propertyName.isEmpty ? propertyId : propertyName)
                : "\((propertyName.isEmpty ? propertyId : propertyName)) • \(projectName)"

            return PropertyProjectOption(
                key: propertyId,
                label: label,
                property_name: propertyName.isEmpty ? nil : propertyName,
                project_name: projectName.isEmpty ? nil : projectName,
                project_id: projectId.isEmpty ? nil : projectId
            )
        }

        return mapped.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }
}

// MARK: - Helpers

private let PAGE_SIZE = 20

private func norm(_ value: String?) -> String {
    let s = (value ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    let replaced = s
        .replacingOccurrences(of: "_", with: " ")
        .replacingOccurrences(of: "-", with: " ")
    let filtered = replaced.map { ch in
        ch.isLetter || ch.isNumber || ch.isWhitespace ? ch : " "
    }
    return String(filtered).split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

private func normalizeStatusKey(_ s: String?) -> String {
    let v = norm(s)
    guard !v.isEmpty else { return "" }
    return v.replacingOccurrences(of: " ", with: "_")
}

private func normalizeRowStatusKey(_ row: InventoryRequestHeader) -> String {
    let st = (row.master_status ?? row.status ?? "").lowercased()
    if st.contains("partially") { return "partially_issued" }
    return normalizeStatusKey(st)
}

private func rowMatchesSelectedProperty(_ row: InventoryRequestHeader, selected: String, options: [PropertyProjectOption]) -> Bool {
    if selected.isEmpty { return true }

    let rowPid = (row.property_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !rowPid.isEmpty, rowPid == selected { return true }

    let rowPropName = norm(row.canonical_property_name ?? row.property_name)
    guard !rowPropName.isEmpty else { return false }

    guard let opt = options.first(where: { $0.key == selected }) else { return false }
    let optName = norm(opt.property_name ?? opt.label)
    return !optName.isEmpty && rowPropName.contains(optName)
}

private func applyClientSideFilters(
    rows: [InventoryRequestHeader],
    selectedStatus: String,
    selectedProperty: String,
    propertyOptions: [PropertyProjectOption]
) -> [InventoryRequestHeader] {
    rows.filter { row in
        let statusOK = selectedStatus.isEmpty || normalizeRowStatusKey(row) == selectedStatus
        let propertyOK = selectedProperty.isEmpty || rowMatchesSelectedProperty(row, selected: selectedProperty, options: propertyOptions)
        return statusOK && propertyOK
    }
}

// MARK: - Date Helpers

private let istTimeZone = TimeZone(identifier: "Asia/Kolkata")!

private func parseBackendDate(_ raw: String?) -> Date? {
    guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)

    // ISO8601 with fractional seconds
    let isoFrac = ISO8601DateFormatter()
    isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = isoFrac.date(from: value) { return d }

    // ISO8601 without fractional seconds
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]
    if let d = iso.date(from: value) { return d }

    // Common backend formats without timezone, treat as UTC
    let formats = [
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd'T'HH:mm:ss.SSS",
        "yyyy-MM-dd HH:mm:ss.SSS",
        "yyyy-MM-dd"
    ]

    for format in formats {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = format
        if let d = f.date(from: value) {
            return d
        }
    }

    return nil
}

private func formatISTDateTime(_ raw: String) -> String {
    guard let d = parseBackendDate(raw) else { return "—" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.timeZone = istTimeZone
    f.dateFormat = "dd MMM yyyy, HH:mm"
    return f.string(from: d)
}

private func formatISTDateOnlyTitle(_ raw: String) -> String {
    guard let d = parseBackendDate(raw) else { return "Unknown Date" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.timeZone = istTimeZone
    f.dateFormat = "dd MMM yyyy"
    return f.string(from: d)
}

private func istSortKey(_ raw: String?) -> String {
    guard let d = parseBackendDate(raw) else { return "0000-00-00" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.timeZone = istTimeZone
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

private func sortTimestamp(_ raw: String?) -> TimeInterval {
    parseBackendDate(raw)?.timeIntervalSince1970 ?? 0
}

// MARK: - Styles

fileprivate func statusBg(_ s: String) -> Color {
    let s = s.lowercased()
    if s.contains("requested") { return Color(red: 0.92, green: 0.97, blue: 0.93) }
    if s.contains("raised") { return Color(red: 0.91, green: 0.94, blue: 0.996) }
    if s.contains("issued") && s.contains("partially") { return Color(red: 0.99, green: 0.94, blue: 0.90) }
    if s.contains("issued") { return Color(red: 1.0, green: 0.95, blue: 0.90) }
    if s.contains("rejected") { return Color(red: 0.99, green: 0.92, blue: 0.92) }
    if s.contains("closed") { return Color(red: 0.93, green: 0.95, blue: 1.0) }
    return Color(red: 0.945, green: 0.949, blue: 0.957)
}

fileprivate func statusFg(_ s: String) -> Color {
    let s = s.lowercased()
    if s.contains("requested") { return Color(red: 0.074, green: 0.416, blue: 0.227) }
    if s.contains("raised") { return Color(red: 0.118, green: 0.227, blue: 0.541) }
    if s.contains("issued") && s.contains("partially") { return Color(red: 0.604, green: 0.204, blue: 0.071) }
    if s.contains("issued") { return Color(red: 0.69, green: 0.35, blue: 0.094) }
    if s.contains("rejected") { return Color(red: 0.557, green: 0.106, blue: 0.106) }
    if s.contains("closed") { return Color(red: 0.216, green: 0.188, blue: 0.639) }
    return Color(red: 0.18, green: 0.18, blue: 0.18)
}

// MARK: - Filter Sheet

private let statusOptions: [(key: String, label: String)] = [
    ("requested", "Requested"),
    ("raised", "Raised"),
    ("issued", "Issued"),
    ("rejected", "Rejected"),
    ("partially_issued", "Partial"),
    ("closed", "Closed")
]

private struct FilterSheetView: View {
    @Binding var isPresented: Bool

    @Binding var draftSelectedStatus: String
    @Binding var draftSelectedProperty: String
    @Binding var draftPropertySearch: String
    @Binding var draftPropertyPickerOpen: Bool

    let propertyOptions: [PropertyProjectOption]
    let onClear: () -> Void
    let onApply: () -> Void

    private var filteredPropertyOptions: [PropertyProjectOption] {
        let q = norm(draftPropertySearch)
        guard !q.isEmpty else { return propertyOptions }
        return propertyOptions.filter { $0.key == "all" || norm($0.label).contains(q) }
    }

    private var selectedPropertySummary: String {
        if draftSelectedProperty.isEmpty {
            return "All Properties"
        }
        if let found = propertyOptions.first(where: { $0.key == draftSelectedProperty }) {
            return found.label
        }
        return "1 Property"
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { isPresented = false }

            VStack(spacing: 0) {
                handleBar()
                headerBar()

                ScrollView {
                    VStack(spacing: 12) {
                        statusSection()
                        propertySection()
                    }
                    .padding(16)
                }

                footerButtons()
            }
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.white)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    @ViewBuilder
    private func handleBar() -> some View {
        Capsule()
            .fill(Color.gray.opacity(0.25))
            .frame(width: 44, height: 5)
            .padding(.top, 10)
            .padding(.bottom, 10)
    }

    @ViewBuilder
    private func headerBar() -> some View {
        HStack {
            Text("Filter Requests")
                .font(.headline)
                .fontWeight(.bold)

            Spacer()

            Button {
                isPresented = false
            } label: {
                ZStack {
                    Circle()
                        .fill(Color(.systemGray6))
                        .frame(width: 40, height: 40)
                    Image(systemName: "xmark")
                        .foregroundStyle(.primary)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func statusSection() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Status").font(.headline)
                Spacer()
                Text("Single select")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            FlowLayout(spacing: 10) {
                ForEach(statusOptions, id: \.key) { item in
                    let active = (draftSelectedStatus == item.key)
                    Button {
                        draftSelectedStatus = active ? "" : item.key
                    } label: {
                        Text(item.label)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(active ? Color.blue : Color.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(
                                Capsule().fill(active ? Color.blue.opacity(0.1) : Color.white)
                            )
                            .overlay(
                                Capsule().stroke(active ? Color.blue : Color.gray.opacity(0.35), lineWidth: 1)
                            )
                    }
                }
            }

            if !draftSelectedStatus.isEmpty {
                Text("Tap selected status again to clear.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.gray.opacity(0.15)))
    }

    @ViewBuilder
    private func propertySection() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Property").font(.headline)
                Spacer()
                Text("Single select")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    draftPropertyPickerOpen.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.blue.opacity(0.1))
                            .frame(width: 34, height: 34)
                        Image(systemName: "building.2")
                            .foregroundStyle(.blue)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Selected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(selectedPropertySummary)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: draftPropertyPickerOpen ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(.systemGray6)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15)))
            }

            if draftPropertyPickerOpen {
                propertyPicker()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.gray.opacity(0.15)))
    }

    @ViewBuilder
    private func propertyPicker() -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Search property / project...", text: $draftPropertySearch)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled(true)

                if !draftPropertySearch.isEmpty {
                    Button {
                        draftPropertySearch = ""
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.15)))

            ScrollView {
                VStack(spacing: 10) {
                    propertyRow(
                        title: "All Properties",
                        active: draftSelectedProperty.isEmpty,
                        action: { draftSelectedProperty = "" }
                    )

                    ForEach(filteredPropertyOptions.filter { $0.key != "all" }) { p in
                        propertyRow(
                            title: p.label,
                            active: draftSelectedProperty == p.key,
                            action: {
                                draftSelectedProperty = (draftSelectedProperty == p.key) ? "" : p.key
                            }
                        )
                    }
                }
            }
            .frame(maxHeight: 280)

            if !draftSelectedProperty.isEmpty {
                Text("Tap selected property again to clear.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15)))
    }

    @ViewBuilder
    private func footerButtons() -> some View {
        HStack(spacing: 12) {
            Button(action: onClear) {
                Text("Clear")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(.systemGray6)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15)))
            }

            Button(action: onApply) {
                Text("Apply Filters")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.blue))
            }
        }
        .padding(16)
        .background(Color.white)
        .overlay(Divider(), alignment: .top)
    }

    @ViewBuilder
    private func propertyRow(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(active ? .blue : .secondary)

                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(active ? .blue : .primary)
                    .multilineTextAlignment(.leading)

                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(active ? Color.blue.opacity(0.06) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(active ? Color.blue : Color.gray.opacity(0.15), lineWidth: 1)
            )
        }
    }
}

// MARK: - Utility Flow Layout

private struct FlowLayout<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: spacing)], spacing: spacing) {
            content
        }
    }
}

// MARK: - Search Bar

private struct SearchBarWithActions: View {
    @Binding var text: String
    let isAnyFilterApplied: Bool
    let onFilterTap: () -> Void
    let onResetTap: () -> Void
    let onTextChanged: (String) -> Void
    let onClearSearch: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Search request / project / property...", text: $text)
                    .onChange(of: text) { _, newValue in
                        onTextChanged(newValue)
                    }
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled(true)

                if !text.isEmpty {
                    Button {
                        onClearSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15)))

            Button(action: onFilterTap) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.white)
                        .frame(width: 46, height: 46)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15)))
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(.blue)
                }
            }

            if isAnyFilterApplied {
                Button(action: onResetTap) {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark")
                        Text("Reset")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.15)))
                }
            }
        }
    }
}

// MARK: - Card

private struct RequestCardView: View {
    let item: InventoryRequestHeader

    var body: some View {
        let bg = statusBg(item.master_status ?? item.status ?? "")
        let fg = statusFg(item.master_status ?? item.status ?? "")
        let meta = [item.canonical_project_name, item.canonical_property_name]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " • ")

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.blue.opacity(0.10))
                        .frame(width: 40, height: 40)

                    Image(systemName: "cube.box")
                        .foregroundStyle(.blue)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.item_name?.isEmpty == false ? item.item_name! : "—")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(meta.isEmpty ? "—" : meta)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Text((item.master_status ?? item.status ?? "").uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(fg)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(bg)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(fg.opacity(0.25), lineWidth: 1)
                    )
            }

            HStack(spacing: 10) {
                metaPill(icon: "clock", text: item.created_at.map(formatISTDateTime) ?? "—")

                if let engineer = item.engineer_name, !engineer.isEmpty {
                    metaPill(icon: "person", text: engineer)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.gray.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 4)
    }

    @ViewBuilder
    private func metaPill(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color(.systemGray6)))
        .overlay(Capsule().stroke(Color.gray.opacity(0.12), lineWidth: 1))
    }
}

// MARK: - Main View

struct StockManagerView: View {
    let employeeCode: String?
    let parentStatus: String?

    @Environment(\.dismiss) private var dismiss

    @State private var allRequests: [InventoryRequestHeader] = []
    @State private var propertyOptions: [PropertyProjectOption] = [
        PropertyProjectOption(key: "all", label: "All Properties", property_name: nil, project_name: nil, project_id: nil)
    ]

    @State private var searchQuery: String = ""
    @State private var selectedStatus: String = ""
    @State private var selectedProperty: String = ""

    @State private var draftSelectedStatus: String = ""
    @State private var draftSelectedProperty: String = ""
    @State private var draftPropertySearch: String = ""
    @State private var draftPropertyPickerOpen: Bool = true
    @State private var filterOpen = false

    @State private var isInitialLoading = true
    @State private var isQueryLoading = false
    @State private var isPaging = false
    @State private var hasMore = true
    @State private var offset = 0
    @State private var errorMsg: String?

    @State private var searchTask: Task<Void, Never>?

    private var effectiveParentStatus: String {
        normalizeStatusKey(parentStatus)
    }

    private var effectiveSelectedStatus: String {
        effectiveParentStatus.isEmpty ? selectedStatus : effectiveParentStatus
    }

    private var isAnyFilterApplied: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || !selectedStatus.isEmpty
        || !selectedProperty.isEmpty
    }

    private var sections: [DateSection] {
        guard !allRequests.isEmpty else { return [] }

        let grouped = Dictionary(grouping: allRequests) { row in
            istSortKey(row.created_at)
        }

        return grouped.map { key, items in
            let sortedItems = items.sorted {
                sortTimestamp($0.created_at) > sortTimestamp($1.created_at)
            }

            let title: String
            if let anyDate = sortedItems.first?.created_at, parseBackendDate(anyDate) != nil {
                title = formatISTDateOnlyTitle(anyDate)
            } else {
                title = "Unknown Date"
            }

            return DateSection(
                id: key,
                title: title,
                sortKey: key,
                items: sortedItems
            )
        }
        .sorted { $0.sortKey > $1.sortKey }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()

            VStack(spacing: 0) {

                VStack(spacing: 10) {
                    SearchBarWithActions(
                        text: $searchQuery,
                        isAnyFilterApplied: isAnyFilterApplied,
                        onFilterTap: openFilter,
                        onResetTap: clearAllAppliedFilters,
                        onTextChanged: handleSearchChange,
                        onClearSearch: clearSearch
                    )

                    if isInitialLoading || isQueryLoading {
                        ProgressView()
                            .tint(.blue)
                            .padding(.bottom, 4)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                content
            }

            if filterOpen {
                FilterSheetView(
                    isPresented: $filterOpen,
                    draftSelectedStatus: $draftSelectedStatus,
                    draftSelectedProperty: $draftSelectedProperty,
                    draftPropertySearch: $draftPropertySearch,
                    draftPropertyPickerOpen: $draftPropertyPickerOpen,
                    propertyOptions: propertyOptions,
                    onClear: clearDraft,
                    onApply: applyFilters
                )
                .transition(.move(edge: .bottom))
                .zIndex(10)
            }
        }
        .navigationBarBackButtonHidden(true)
        .task {
            await loadProperties()
            await fetchPage(reset: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let errorMsg, allRequests.isEmpty {
            VStack(spacing: 10) {
                Text("Error")
                    .font(.headline)
                Text(errorMsg)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("Retry") {
                    Task { await fetchPage(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else if sections.isEmpty && !isInitialLoading && !isQueryLoading {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.secondary)

                Text("No results found")
                    .fontWeight(.semibold)

                Text("Try changing filters or search keywords.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "calendar")
                                    .foregroundStyle(.blue)
                                Text(section.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white))
                            .overlay(Capsule().stroke(Color.gray.opacity(0.15), lineWidth: 1))

                            ForEach(section.items) { req in
                                NavigationLink {
                                    StockRequestDetailsView(
                                        requestId: String(req.request_id),
                                        projectName: req.project_name ?? "",
                                        propertyName: req.property_name ?? "",
                                        engineerName: req.engineer_name ?? "",
                                        deliDate: req.deli_date ?? "",
                                        employeeCode: employeeCode
                                    )
                                } label: {
                                    RequestCardView(item: req)
                                        .onAppear {
                                            if req.id == allRequests.last?.id {
                                                loadMoreIfNeeded()
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if isPaging {
                        HStack {
                            Spacer()
                            ProgressView().tint(.blue).padding()
                            Spacer()
                        }
                    } else {
                        Color.clear.frame(height: 12)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
            }
            .refreshable {
                await fetchPage(reset: true)
            }
        }
    }

    // MARK: - Actions

    private func openFilter() {
        draftSelectedStatus = selectedStatus
        draftSelectedProperty = selectedProperty
        draftPropertySearch = ""
        draftPropertyPickerOpen = true

        withAnimation(.easeInOut(duration: 0.2)) {
            filterOpen = true
        }
    }

    private func clearDraft() {
        draftSelectedStatus = ""
        draftSelectedProperty = ""
        draftPropertySearch = ""
        draftPropertyPickerOpen = true
    }

    private func applyFilters() {
        selectedStatus = draftSelectedStatus
        selectedProperty = draftSelectedProperty

        withAnimation(.easeInOut(duration: 0.2)) {
            filterOpen = false
        }

        Task {
            isQueryLoading = true
            await fetchPage(reset: true)
        }
    }

    private func clearAllAppliedFilters() {
        searchTask?.cancel()
        searchQuery = ""
        selectedStatus = ""
        selectedProperty = ""

        Task {
            isQueryLoading = true
            await fetchPage(reset: true)
        }
    }

    private func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""

        Task {
            isQueryLoading = true
            await fetchPage(reset: true)
        }
    }

    private func handleSearchChange(_ newValue: String) {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { isQueryLoading = true }
            await fetchPage(reset: true)
        }
    }

    private func loadMoreIfNeeded() {
        guard hasMore, !isPaging, !isInitialLoading, !isQueryLoading else { return }
        Task {
            isPaging = true
            await fetchPage(reset: false)
        }
    }

    // MARK: - Loading

    private func loadProperties() async {
        do {
            let props = try await RequestsAPI.fetchProperties()
            await MainActor.run {
                self.propertyOptions = [
                    PropertyProjectOption(key: "all", label: "All Properties", property_name: nil, project_name: nil, project_id: nil)
                ] + props
            }
        } catch {
            print("Failed to load properties: \(error)")
        }
    }

    private func fetchPage(reset: Bool) async {
        if !reset && !hasMore { return }

        if reset {
            await MainActor.run {
                errorMsg = nil
                offset = 0
                hasMore = true
                allRequests = []
            }
        }

        do {
            let result = try await RequestsAPI.fetchRequests(
                limit: PAGE_SIZE,
                offset: reset ? 0 : offset,
                search: searchQuery,
                status: effectiveSelectedStatus,
                property: selectedProperty
            )

            let filteredRows = applyClientSideFilters(
                rows: result.rows,
                selectedStatus: effectiveSelectedStatus,
                selectedProperty: selectedProperty,
                propertyOptions: propertyOptions
            )

            await MainActor.run {
                if reset {
                    var seen = Set<String>()
                    let unique = filteredRows.filter { seen.insert($0.id).inserted }
                    self.allRequests = unique
                    self.offset = unique.count
                } else {
                    let existing = Set(allRequests.map(\.id))
                    let uniqueIncoming = filteredRows.filter { !existing.contains($0.id) }
                    self.allRequests.append(contentsOf: uniqueIncoming)
                    self.offset = self.allRequests.count
                }

                self.hasMore = result.hasMore && !result.rows.isEmpty
                self.isInitialLoading = false
                self.isQueryLoading = false
                self.isPaging = false
            }
        } catch {
            await MainActor.run {
                self.errorMsg = error.localizedDescription
                self.isInitialLoading = false
                self.isQueryLoading = false
                self.isPaging = false
                if reset { self.allRequests = [] }
            }
        }
    }
}

// MARK: - Preview

struct StockManagerView_Previews: PreviewProvider {
    static var previews: some View {
        StockManagerView(
            employeeCode: "EMP_123",
            parentStatus: nil
        )
        .frame(minWidth: 430, minHeight: 800)
    }
}
