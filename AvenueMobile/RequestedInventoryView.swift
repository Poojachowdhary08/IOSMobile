import SwiftUI

// MARK: - Cross-platform shims
#if os(iOS)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

private extension Color {
    static var appBG: Color {
        #if os(iOS)
        Color(UIColor.systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
    static var groupBG: Color {
        #if os(iOS)
        Color(UIColor.systemGray6)
        #else
        Color(nsColor: .underPageBackgroundColor)
        #endif
    }
    static var cardBG: Color { .white }
}

// MARK: - Model

public struct InventoryRequestDTO: Codable, Identifiable, Hashable {
    public var id: String { request_id }
    public let request_id: String
    public let item_name: String?
    public let status: String?
    public let warehouse: String?
    public let requested_quantity: Double?
    public let project_name: String?
    public let item_type: String?
    public let property_name: String?
    public let p_req_id: String?
    public let deli_date: String?
    public let created_at: String?
}

// MARK: - Envelopes

private struct InventoryRequestsEnvelope: Decodable {
    let success: Bool?
    let requests: [InventoryRequestDTO]?
}

private struct InventoryRequestHeaderBridge: Decodable {
    let request_id: String
    let engineer_id: String?
    let project_name: String?
    let property_name: String?
    let deli_date: String?
    let created_at: String?
    let engineer_name: String?
    let status: String?
    let master_status: String?
}

// MARK: - Status helpers
// Prefixed "Req" to avoid collision with any other StatusKey in the project

private enum ReqStatusKey: String, CaseIterable {
    case all, requested, raised, issued, rejected

    static func normalized(from raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func from(_ raw: String?) -> ReqStatusKey {
        switch normalized(from: raw) {
        case "requested": return .requested
        case "raised":    return .raised
        case "issued":    return .issued
        case "rejected":  return .rejected
        default:          return .all
        }
    }

    var label: String {
        switch self {
        case .all:       return "ALL"
        case .requested: return "REQUESTED"
        case .raised:    return "RAISED"
        case .issued:    return "ISSUED"
        case .rejected:  return "REJECTED"
        }
    }

    var badgeColors: (bg: Color, fg: Color, stroke: Color) {
        switch self {
        case .requested: return (Color(reqHex: 0xD1E7DD), Color(reqHex: 0x155724), Color(reqHex: 0x155724).opacity(0.25))
        case .raised:    return (Color(reqHex: 0xDBEAFE), Color(reqHex: 0x1E3A8A), Color(reqHex: 0x1E3A8A).opacity(0.25))
        case .issued:    return (Color(reqHex: 0xF7D7C3), Color(reqHex: 0xF26A16), Color(reqHex: 0xF26A16).opacity(0.25))
        case .rejected:  return (Color(reqHex: 0xF5C6CB), Color(reqHex: 0x721C24), Color(reqHex: 0x721C24).opacity(0.25))
        case .all:       return (Color(reqHex: 0xE7E7FF), Color(reqHex: 0x6C63FF), Color(reqHex: 0x6C63FF).opacity(0.25))
        }
    }
}

// Private Color init so it never collides with hex extensions in other files
private extension Color {
    init(reqHex: UInt32) {
        self = Color(
            red:   Double((reqHex >> 16) & 0xFF) / 255.0,
            green: Double((reqHex >> 8)  & 0xFF) / 255.0,
            blue:  Double(reqHex         & 0xFF) / 255.0
        )
    }
}

// MARK: - Search field (private to this file)

private struct ReqSearchField: View {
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
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.groupBG))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.06)))
    }
}

private struct ReqStatusBadge: View {
    let key: ReqStatusKey
    var body: some View {
        let c = key.badgeColors
        Text(key.label)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(Capsule().fill(c.bg))
            .overlay(Capsule().stroke(c.stroke))
            .foregroundStyle(c.fg)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

// MARK: - Row Card

private struct RequestRow: View {
    let item: InventoryRequestDTO
    let hasChildren: Bool
    let isExpanded: Bool
    let toggleExpand: () -> Void

    var statusKey: ReqStatusKey { ReqStatusKey.from(item.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text((item.item_name ?? "").isEmpty ? "—" : item.item_name!)
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.project_name  ?? "No Project").foregroundStyle(.primary)
                        Text(item.property_name ?? "No Property").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    ReqStatusBadge(key: statusKey)
                    if hasChildren {
                        Button(action: toggleExpand) {
                            Image(systemName: "chevron.down")
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isExpanded)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(statusKey.badgeColors.fg)
                                .padding(6)
                                .background(Circle().fill(statusKey.badgeColors.bg))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.cardBG))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.black.opacity(0.07)))
        .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 4)
    }
}

// MARK: - Service

private enum RequestedInventoryAPI {
    private static let base = "https://prod.datso.io"

    static func fetchAll(employeeCode: String?) async throws -> [InventoryRequestDTO] {
        var url: URL
        if let code = employeeCode?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let comps = URLComponents(string: "\(base)/all-requests/\(code)")?
                .addingQueryItems([
                    .init(name: "parent_only",     value: "true"),
                    .init(name: "include_remarks", value: "false"),
                    .init(name: "limit",           value: "9"),
                    .init(name: "offset",          value: "0")
                ]) {
            url = comps.url!
        } else if let comps = URLComponents(string: "\(base)/all-requests")?
                    .addingQueryItems([.init(name: "limit", value: "9"),
                                       .init(name: "offset", value: "0")]) {
            url = comps.url!
        } else {
            throw URLError(.badURL)
        }
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return decodeList(data: data, parentId: nil)
    }

    static func fetchChildren(of requestId: String) async throws -> [InventoryRequestDTO] {
        guard let url = URL(string: "\(base)/request/\(requestId)") else { return [] }
        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return decodeList(data: data, parentId: requestId)
    }

    private static func decodeList(data: Data, parentId: String?) -> [InventoryRequestDTO] {
        let dec = JSONDecoder()
        if let env  = try? dec.decode(InventoryRequestsEnvelope.self,     from: data), let l = env.requests { return l }
        if let list = try? dec.decode([InventoryRequestDTO].self,          from: data)                       { return list }
        if let hdrs = try? dec.decode([InventoryRequestHeaderBridge].self, from: data)                       { return hdrs.map { bridge($0, p: parentId) } }
        struct HE: Decodable { let success: Bool?; let requests: [InventoryRequestHeaderBridge]? }
        if let env  = try? dec.decode(HE.self, from: data), let hdrs = env.requests                          { return hdrs.map { bridge($0, p: parentId) } }
        return []
    }

    private static func bridge(_ h: InventoryRequestHeaderBridge, p: String?) -> InventoryRequestDTO {
        InventoryRequestDTO(request_id: h.request_id, item_name: nil,
                            status: h.master_status ?? h.status, warehouse: nil,
                            requested_quantity: nil, project_name: h.project_name,
                            item_type: nil, property_name: h.property_name,
                            p_req_id: p, deli_date: h.deli_date, created_at: h.created_at)
    }
}

private extension URLComponents {
    func addingQueryItems(_ items: [URLQueryItem]) -> URLComponents {
        var c = self
        if c.queryItems == nil { c.queryItems = [] }
        c.queryItems?.append(contentsOf: items)
        return c
    }
}

// MARK: - Main View

struct RequestedInventoryView: View {
    let onBack: (() -> Void)?
    let onHome: (() -> Void)?
    let employeeCodeParam: String?

    // Pass these so MasterItemsView has context when opened via +
    var projectId:       String = ""
    var propertyId:      String = ""
    var propertyName:    String = ""
    var projectLocation: String = ""

    @Environment(\.dismiss) private var dismiss

    @State private var all:                 [InventoryRequestDTO]           = []
    @State private var isLoading            = false
    @State private var errorMessage:        String?                         = nil
    @State private var query               = ""
    @State private var selectedStatus:     ReqStatusKey                    = .all
    @State private var expanded:           Set<String>                     = []
    @State private var children:           [String: [InventoryRequestDTO]] = [:]
    @State private var loadingChild:       Set<String>                     = []
    @State private var parentsWithChildren: Set<String>                    = []
    @State private var goToMasterItems     = false
    @State private var selected:           InventoryRequestDTO?            = nil

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 320), spacing: 12)]
    }

    private var filteredParents: [InventoryRequestDTO] {
        let base     = all.filter { $0.p_req_id == nil }
        let searched = base.filter { item in
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return [item.item_name, item.status, item.request_id, item.project_name, item.property_name]
                .compactMap { $0?.lowercased() }.contains { $0.contains(q) }
        }
        guard selectedStatus != .all else { return searched }
        return searched.filter { ReqStatusKey.from($0.status) == selectedStatus }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            searchBar
            bodyContent
        }
        .background(Color.appBG.ignoresSafeArea())
        .task { await load() }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        // FIX: MasterItemsView is defined ONLY in MasterItemsView.swift.
        // This file no longer redefines it — no duplicate type, no abort.
        .navigationDestination(isPresented: $goToMasterItems) {
            MasterItemsView(
                employeeCode:    employeeCodeParam,
                projectId:       projectId,
                propertyId:      propertyId,
                propertyName:    propertyName,
                projectLocation: projectLocation
            )
        }
        .navigationDestination(item: $selected) { req in
            EditDeleteInventoryView(
                employeeCode: employeeCodeParam ?? "",
                request: EditInventoryRequest(
                    request_id:         req.request_id,
                    item_name:          req.item_name,
                    status:             req.status,
                    warehouse:          req.warehouse,
                    requested_quantity: req.requested_quantity,
                    project_name:       req.project_name,
                    item_type:          req.item_type,
                    property_name:      req.property_name,
                    p_req_id:           req.p_req_id,
                    deli_date:          req.deli_date,
                    created_at:         req.created_at
                )
            )
        }
    }

    // MARK: - Body content

    @ViewBuilder
    private var bodyContent: some View {
        if isLoading {
            VStack(spacing: 10) { ProgressView("Loading inventory requests…") }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.appBG)
        } else if let err = errorMessage {
            VStack(spacing: 10) {
                Text("Failed to load").font(.headline)
                Text(err).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Retry") { Task { await load() } }.buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.appBG)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(filteredParents) { parent in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { selected = parent } label: {
                                RequestRow(
                                    item:         parent,
                                    hasChildren:  parentsWithChildren.contains(parent.request_id),
                                    isExpanded:   expanded.contains(parent.request_id),
                                    toggleExpand: { toggle(parent.request_id) }
                                )
                            }
                            .buttonStyle(.plain)

                            if expanded.contains(parent.request_id) {
                                if loadingChild.contains(parent.request_id) {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text("Loading child requests…").font(.footnote)
                                    }.padding(.horizontal, 6)
                                } else if let kids = children[parent.request_id], !kids.isEmpty {
                                    VStack(spacing: 8) {
                                        ForEach(kids) { child in
                                            Button { selected = child } label: { childCard(child) }
                                                .buttonStyle(.plain)
                                        }
                                    }
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                } else {
                                    Text("No child requests available")
                                        .font(.footnote).foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical, 8)
            }
            .background(Color.appBG)
            .refreshable { await load() }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 0) {
            Button {
                if let onBack { onBack() } else { dismiss() }
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 90/255, green: 90/255, blue: 92/255))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 226/255, green: 232/255, blue: 240/255), lineWidth: 1))
            }.buttonStyle(.plain)

            Spacer()
            Text("Requested Inventory")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                .lineLimit(1)
            Spacer()

            Button { onHome?() } label: {
                Image(systemName: "house")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 90/255, green: 90/255, blue: 92/255))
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
            Rectangle().fill(Color(red: 234/255, green: 234/255, blue: 234/255)).frame(height: 1)
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 10) {
            ReqSearchField(text: $query, placeholder: "Search inventory")

            Menu {
                Picker("Status", selection: $selectedStatus) {
                    ForEach(ReqStatusKey.allCases, id: \.self) { key in
                        Text(key.label).tag(key)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title3).foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.cardBG))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.07)))
                    .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 3)
            }
            .contentShape(Rectangle())

            Button { goToMasterItems = true } label: {
                Image(systemName: "plus")
                    .font(.title3).foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.cardBG))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.07)))
                    .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 3)
                    .accessibilityLabel("Add inventory")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.appBG)
    }

    // MARK: - Child card

    @ViewBuilder
    private func childCard(_ item: InventoryRequestDTO) -> some View {
        let key = ReqStatusKey.from(item.status)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Request ID: \(item.request_id)")
                Spacer()
                ReqStatusBadge(key: key)
            }
            .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 2) {
                if let t  = item.item_type,     !t.isEmpty  { Text("Type: \(t)") }
                if let p  = item.project_name,  !p.isEmpty  { Text(p) }
                if let pp = item.property_name, !pp.isEmpty { Text(pp).foregroundStyle(.secondary) }
            }
            .font(.footnote)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.groupBG))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.06)))
        .padding(.leading, 8)
    }

    // MARK: - Expand / collapse

    private func toggle(_ requestId: String) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            if expanded.contains(requestId) {
                expanded.remove(requestId)
            } else {
                expanded.insert(requestId)
                if children[requestId] == nil && !loadingChild.contains(requestId) {
                    Task { await loadChildren(for: requestId) }
                }
            }
        }
    }

    // MARK: - Data loading
    // FIX: removed withTaskGroup that pre-fetched ALL children on appear —
    // that launched N concurrent network requests and caused "Task 35: abort".
    // Children are now fetched lazily only when the user taps the chevron.

    private func load() async {
        isLoading = true; errorMessage = nil
        defer { isLoading = false }
        do {
            let reqs = try await RequestedInventoryAPI.fetchAll(employeeCode: employeeCodeParam)
            all = reqs
            // Mark all parents as potentially expandable (chevron shown by default).
            // The chevron hides after expand if no children are returned.
            parentsWithChildren = Set(reqs.filter { $0.p_req_id == nil }.map(\.request_id))
        } catch {
            errorMessage = (error as NSError).localizedDescription
        }
    }

    private func loadChildren(for requestId: String) async {
        loadingChild.insert(requestId)
        defer { loadingChild.remove(requestId) }
        let kids = (try? await RequestedInventoryAPI.fetchChildren(of: requestId)) ?? []
        children[requestId] = kids
        // Hide chevron if no children exist
        if kids.isEmpty { parentsWithChildren.remove(requestId) }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        RequestedInventoryView(
            onBack: nil,
            onHome: nil,
            employeeCodeParam: "EMP_CON_004"
        )
    }
}
