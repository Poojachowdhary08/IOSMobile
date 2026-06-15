import SwiftUI
import MapKit
import CoreLocation
import Combine

#if os(iOS)
import UIKit
#endif

// MARK: - Styling

private enum HubPalette {
    static let bg           = Color(red: 245/255, green: 247/255, blue: 251/255)
    static let card         = Color.white
    static let border       = Color(red: 230/255, green: 234/255, blue: 242/255)
    static let text         = Color(red: 27/255,  green: 43/255,  blue: 65/255)
    static let muted        = Color(red: 107/255, green: 122/255, blue: 144/255)
    static let accent       = Color(red: 44/255,  green: 123/255, blue: 229/255)
    static let accentSoft   = Color(red: 232/255, green: 241/255, blue: 1.0)
    static let shadow       = Color(red: 15/255,  green: 23/255,  blue: 42/255)
    static let disabledText = Color(red: 154/255, green: 160/255, blue: 166/255)
    static let danger       = Color(red: 220/255, green: 38/255,  blue: 38/255)
}

private extension View {
    func hubCardStyle() -> some View {
        self
            .background(RoundedRectangle(cornerRadius: 16).fill(HubPalette.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(HubPalette.border, lineWidth: 1))
            .shadow(color: HubPalette.shadow.opacity(0.06), radius: 10, x: 0, y: 4)
    }
}

// MARK: - Models

struct HubUserDetails: Codable, Hashable {
    let employee_code: String?
    let employee_name: String?
    let email: String?
    let first_name: String?
    let last_name: String?
}

private struct PropertyDetailsResponse: Decodable {
    let property: PropertyDetailsDTO?
}

private struct PropertyDetailsDTO: Decodable {
    let propertyid: String?
    let location: String?
    let projectId: String?
    let owner: String?
    let ownerType: String?
    let dimensions: String?
    let remarks: String?
    let constructionphases: String?
    let subtype: String?
    let type: String?
}

private struct InlineDetailRowView: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .center) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(HubPalette.muted)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(HubPalette.text)
            }
            Spacer()
            Text(value.isEmpty ? "-" : value)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(red: 15/255, green: 23/255, blue: 42/255))
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 8)
        .overlay(
            Rectangle()
                .fill(Color(red: 241/255, green: 245/255, blue: 249/255))
                .frame(height: 1),
            alignment: .bottom
        )
    }
}

// MARK: - Section Enum (replaces AnyView switching — no more nested NavigationStack)

private enum HubSection: Equatable {
    case map
    case schedules
    case scheduleCalendar
    case inventory
    case labour
    case documents
    case review

    var id: Int {
        switch self {
        case .map:              return 999
        case .schedules:        return 2
        case .scheduleCalendar: return 2
        case .inventory:        return 3
        case .labour:           return 4
        case .documents:        return 5
        case .review:           return 7
        }
    }

    var footerId: Int { id }
}

// MARK: - Isolated Footer Button

private struct HubFooterNavItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let systemImage: String
}

private struct HubFooterButton: View {
    let item: HubFooterNavItem
    let isSelected: Bool
    let isDisabled: Bool
    let onTap: (Int) -> Void

    var body: some View {
        Button {
            guard !isDisabled else { return }
            onTap(item.id)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(
                        isDisabled ? HubPalette.disabledText :
                        (isSelected ? HubPalette.accent : HubPalette.muted)
                    )
                Text(item.title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(
                        isDisabled ? HubPalette.disabledText :
                        (isSelected ? HubPalette.accent : HubPalette.muted)
                    )
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

private let mapSectionID = 999

// MARK: - Main View

struct PropertyHubView: View {
    let propertyId: String
    let projectId: String
    let propertyName: String
    let projectLocation: String
    let userDetailsJSON: String
    var initialSection: Int = 2

    @Environment(\.dismiss) private var dismiss

    // All mutable state — no AnyView, no nested NavigationStack
    @State private var activeSection: HubSection = .schedules
    @State private var detailsExpanded  = false
    @State private var propertyDetails: PropertyDetailsDTO? = nil
    @State private var propertyLoading  = false
    @State private var online           = true
    @State private var showChats        = false
    @State private var showTaskWorkflow = false

    init(propertyId: String,
         projectId: String,
         propertyName: String,
         projectLocation: String,
         userDetailsJSON: String,
         initialSection: Int = 2) {
        self.propertyId      = propertyId
        self.projectId       = projectId
        self.propertyName    = propertyName
        self.projectLocation = projectLocation
        self.userDetailsJSON = userDetailsJSON
        self.initialSection  = initialSection
    }

    private let avenueLogoURL = "https://avenuerealty.in/wp-content/uploads/2022/12/cropped-Avenue-reality-logo.png"

    private var cleanPropertyId:      String { propertyId.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanProjectId:       String { projectId.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanPropertyName:    String { propertyName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanProjectLocation: String { projectLocation.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var userDetails: HubUserDetails? {
        guard let data = userDetailsJSON.data(using: .utf8) else { return nil }
        if let decoded = try? JSONDecoder().decode(HubUserDetails.self, from: data) { return decoded }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return HubUserDetails(
                employee_code: obj["employee_code"] as? String,
                employee_name: obj["employee_name"] as? String,
                email:         obj["email"] as? String,
                first_name:    obj["first_name"] as? String,
                last_name:     obj["last_name"] as? String
            )
        }
        return nil
    }

    private var workflowUserDetails: TWUserDetails? {
        guard let u = userDetails else { return nil }
        return TWUserDetails(
            employee_code: u.employee_code,
            first_name:    u.first_name,
            last_name:     u.last_name,
            email:         u.email
        )
    }

    private var selectedTitle: String {
        switch activeSection {
        case .map:              return "Map"
        case .schedules,
             .scheduleCalendar: return "Schedules"
        case .inventory:        return "Inventory"
        case .labour:           return "Labour"
        case .documents:        return "Documents"
        case .review:           return "Review"
        }
    }

    private var selectedSubtitle: String {
        switch activeSection {
        case .map:              return "Property location"
        case .schedules,
             .scheduleCalendar: return "View schedules"
        case .inventory:        return "Requested Inventory"
        case .labour:           return "Labour & Contractor"
        case .documents:        return "View documents"
        case .review:           return "Engineer review"
        }
    }

    private var footerItems: [HubFooterNavItem] {[
        .init(id: 0,           title: "Back",      systemImage: "arrow.left"),
        .init(id: 2,           title: "Schedules", systemImage: "calendar"),
        .init(id: 3,           title: "Inventory", systemImage: "list.bullet"),
        .init(id: 4,           title: "Labour",    systemImage: "person.2"),
        .init(id: 5,           title: "Documents", systemImage: "doc.text"),
        .init(id: 7,           title: "Review",    systemImage: "wrench.and.screwdriver")
    ]}

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            VStack(spacing: 12) {
                propertyCard
                sectionCard
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxHeight: .infinity)

            footerBar
        }
        .background(HubPalette.bg.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            chatFAB.padding(.trailing, 18).padding(.bottom, 84)
        }
        .ignoresSafeArea(.keyboard)
        // Modern navigationDestination — no deprecated isActive NavigationLink
        // which caused objc_initWeak weak-ref crashes on iOS 16+
        .navigationDestination(isPresented: $showChats) {
            if let user = userDetails {
                PropertyChatsView(
                    propertyId:  cleanPropertyId,
                    projectId:   cleanProjectId,
                    userDetails: ChatUserDetails(
                        employee_code: user.employee_code ?? "",
                        first_name:    user.first_name ?? (user.employee_name ?? ""),
                        last_name:     user.last_name,
                        email:         user.email ?? ""
                    )
                )
                .ignoresSafeArea(.keyboard)
            } else {
                Text("Failed to parse user details").padding()
            }
        }
        .navigationDestination(isPresented: $showTaskWorkflow) {
            TaskWorkflowWrapperView(
                propertyId:  cleanPropertyId,
                userDetails: workflowUserDetails,
                onHome: { dismiss() }
            )
            .ignoresSafeArea(.keyboard)
        }
        .onAppear {
            online = true
            activeSection = sectionFromInt(initialSection)
        }
        .navigationBarBackButtonHidden(true)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            AsyncImage(url: URL(string: avenueLogoURL)) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit()
                case .failure: Text("Avenue").font(.headline).foregroundStyle(HubPalette.text)
                case .empty: ProgressView()
                @unknown default: EmptyView()
                }
            }
            .frame(width: 68, height: 40)

            Spacer()
            Text(selectedTitle)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                .lineLimit(1)
            Spacer()

            Button { dismiss() } label: {
                Image(systemName: "house")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .frame(width: 34, height: 34)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Color.white)
        .overlay(
            Rectangle()
                .fill(Color(red: 234/255, green: 234/255, blue: 234/255))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    // MARK: - Property Card

    private var propertyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Text(cleanPropertyName.isEmpty
                     ? (cleanPropertyId.isEmpty ? "Property" : cleanPropertyId)
                     : cleanPropertyName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(HubPalette.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button { activeSection = .map } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "map").font(.system(size: 14, weight: .medium))
                            Text("Map").font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(HubPalette.accent)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(HubPalette.accentSoft)
                        .overlay(Capsule().stroke(HubPalette.border, lineWidth: 1))
                        .clipShape(Capsule())
                    }.buttonStyle(.plain)

                    Button { toggleDetails() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: detailsExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 14, weight: .medium))
                            Text(detailsExpanded ? "Hide" : "Show")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(HubPalette.muted)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color(red: 248/255, green: 250/255, blue: 252/255))
                        .overlay(Capsule().stroke(HubPalette.border, lineWidth: 1))
                        .clipShape(Capsule())
                    }.buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "location").font(.system(size: 14)).foregroundStyle(HubPalette.muted)
                Text(cleanProjectLocation.isEmpty ? "Location not available" : cleanProjectLocation)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HubPalette.muted)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Image(systemName: "key").font(.system(size: 14)).foregroundStyle(HubPalette.muted)
                Text(cleanPropertyId.isEmpty ? "-" : cleanPropertyId)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HubPalette.muted)
                    .lineLimit(1)
            }

            if detailsExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    Divider().padding(.top, 4).padding(.bottom, 6)
                    if !online {
                        Text("Offline: showing only basic info.")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(HubPalette.danger)
                            .padding(.bottom, 8)
                    } else if propertyLoading {
                        HStack(spacing: 8) {
                            ProgressView().tint(HubPalette.accent)
                            Text("Loading details...")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(HubPalette.muted)
                        }.padding(.vertical, 6)
                    } else {
                        InlineDetailRowView(icon: "tag",                label: "Type",       value: propertyDetails?.type               ?? "-")
                        InlineDetailRowView(icon: "square.stack.3d.up", label: "Sub Type",   value: propertyDetails?.subtype            ?? "-")
                        InlineDetailRowView(icon: "hammer",             label: "Phases",     value: propertyDetails?.constructionphases ?? "-")
                        InlineDetailRowView(icon: "ruler",              label: "Dimensions", value: propertyDetails?.dimensions         ?? "-")
                        InlineDetailRowView(icon: "person",             label: "Owner",      value: propertyDetails?.owner              ?? "-")
                        InlineDetailRowView(icon: "briefcase",          label: "Owner Type", value: propertyDetails?.ownerType          ?? "-")
                        InlineDetailRowView(icon: "text.bubble",        label: "Remarks",    value: propertyDetails?.remarks            ?? "-")
                    }
                }
            }
        }
        .padding(12)
        .hubCardStyle()
    }

    // MARK: - Section Card
    // FIX: Removed NavigationStack entirely — was nested inside parent NavigationStack
    // causing abort(). Section content is switched via @State enum, not AnyView.

    private var sectionCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(selectedSubtitle)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(HubPalette.text)
                Spacer()
                if activeSection == .schedules || activeSection == .scheduleCalendar {
                    schedulesToolbar
                }
            }
            .padding(.bottom, 6)

            // Switch on enum — no AnyView, no NavigationStack
            ScrollView {
                sectionContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                Spacer(minLength: 90)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hubCardStyle()
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch activeSection {

        case .map:
            PropertyDetailsView(
                propertyId:       cleanPropertyId,
                propertyLocation: cleanProjectLocation
            )

        case .schedules:
            ViewSchedulesFormView(
                propertyId:  cleanPropertyId,
                userDetails: SchedulesUserDetails(
                    first_name:    userDetails?.first_name,
                    last_name:     userDetails?.last_name,
                    employee_code: userDetails?.employee_code
                ),
                onNavigateToSection: { sectionId in
                    activeSection = sectionFromInt(sectionId)
                }
            )

        case .scheduleCalendar:
            TaskScheduleView(
                propertyId:  cleanPropertyId,
                userDetails: TSUserDetails(
                    first_name:    userDetails?.first_name,
                    last_name:     userDetails?.last_name,
                    employee_code: userDetails?.employee_code
                )
            )

        case .inventory:
            PropertyInventoryView(
                propertyId:      cleanPropertyId,
                projectId:       cleanProjectId,
                propertyName:    cleanPropertyName,
                projectLocation: cleanProjectLocation,
                userDetails: InventoryUserDetails(
                    email:         userDetails?.email,
                    employee_code: userDetails?.employee_code,
                    first_name:    userDetails?.first_name,
                    last_name:     userDetails?.last_name,
                    job_title:     nil,
                    phone_number:  nil
                )
            )

        case .labour:
            PropertyWorkersView(
                propertyId: cleanPropertyId,
                projectId:  cleanProjectId,
                userDetails: PWUserDetails(
                    email:         userDetails?.email,
                    employee_code: userDetails?.employee_code,
                    first_name:    userDetails?.first_name,
                    last_name:     userDetails?.last_name,
                    job_title:     nil,
                    phone_number:  nil
                ),
                onBackToSection: { section in
                    activeSection = sectionFromInt(section)
                }
            )

        case .documents:
            PropertyHistoryView(propertyId: cleanPropertyId)

        case .review:
            if let user = userDetails {
                PropertyReviewEngineerView(
                    propertyId: cleanPropertyId,
                    projectId:  cleanProjectId,
                    userDetails: PropertyUserDetails(
                        email:         user.email         ?? "",
                        first_name:    user.first_name    ?? "",
                        last_name:     user.last_name     ?? "",
                        employee_code: user.employee_code ?? ""
                    )
                )
            } else {
                Text("Failed to parse user details.")
                    .foregroundStyle(.secondary)
                    .padding()
            }
        }
    }

    // MARK: - Schedules Toolbar

    private var schedulesToolbar: some View {
        HStack(spacing: 6) {
            Button { activeSection = .schedules } label: {
                toolbarIcon("list.bullet")
            }.buttonStyle(.plain)

            if online {
                Button { showTaskWorkflow = true } label: {
                    toolbarIcon("point.3.connected.trianglepath.dotted")
                }.buttonStyle(.plain)

                Button { activeSection = .scheduleCalendar } label: {
                    toolbarIcon("calendar")
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(Color(red: 243/255, green: 246/255, blue: 251/255))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(HubPalette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func toolbarIcon(_ system: String) -> some View {
        Image(systemName: system)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(HubPalette.text)
            .padding(6)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 0) {
            ForEach(footerItems) { item in
                HubFooterButton(
                    item: item,
                    isSelected: activeSection.footerId == item.id,
                    isDisabled: isDisabledOffline(item.id),
                    onTap: handleFooterTap
                )
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 72)
        .background(Color.white)
        .overlay(Rectangle().fill(HubPalette.border).frame(height: 1), alignment: .top)
    }

    // MARK: - FAB

    private var chatFAB: some View {
        Button { openChats() } label: {
            ZStack {
                Circle()
                    .fill(Color(red: 62/255, green: 121/255, blue: 247/255))
                    .frame(width: 56, height: 56)
                Image(systemName: "message.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 4)
        }.buttonStyle(.plain)
    }

    // MARK: - Actions

    private func sectionFromInt(_ id: Int) -> HubSection {
        switch id {
        case 999: return .map
        case 2:   return .schedules
        case 3:   return .inventory
        case 4:   return .labour
        case 5:   return .documents
        case 7:   return .review
        default:  return .schedules
        }
    }

    private func toggleDetails() {
        withAnimation(.easeInOut(duration: 0.2)) { detailsExpanded.toggle() }
        if detailsExpanded && propertyDetails == nil && !propertyLoading && online {
            Task { await fetchPropertyDetails() }
        }
    }

    private func openChats() {
        guard online else { return }
        showChats = true
    }

    private func handleFooterTap(_ id: Int) {
        if id == 0 { dismiss(); return }
        guard !isDisabledOffline(id) else { return }
        activeSection = sectionFromInt(id)
    }

    private func isDisabledOffline(_ id: Int) -> Bool {
        !online && (id == 5 || id == 7 || id == mapSectionID)
    }

    // MARK: - Fetch Property Details

    private func fetchPropertyDetails() async {
        guard !cleanPropertyId.isEmpty, online else { return }
        propertyLoading = true
        defer { propertyLoading = false }
        do {
            let url = URL(string: "https://test.datso.io/properties/\(cleanPropertyId)")!
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else { return }

            if let decoded = try? JSONDecoder().decode(PropertyDetailsResponse.self, from: data) {
                propertyDetails = decoded.property
                return
            }
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let p    = dict["property"] as? [String: Any] {
                propertyDetails = PropertyDetailsDTO(
                    propertyid:         p["propertyid"]         as? String,
                    location:           p["location"]           as? String,
                    projectId:          p["projectId"]          as? String,
                    owner:              p["owner"]              as? String,
                    ownerType:          p["ownerType"]          as? String,
                    dimensions:         p["dimensions"]         as? String,
                    remarks:            p["remarks"]            as? String,
                    constructionphases: p["constructionphases"] as? String,
                    subtype:            p["subtype"]            as? String,
                    type:               p["type"]               as? String
                )
            }
        } catch {
            propertyDetails = nil
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        PropertyHubView(
            propertyId:      "LAK_RES_001_BusinessHub",
            projectId:       "LAK_RES_001",
            propertyName:    "Sample Villa",
            projectLocation: "Vijayawada, Andhra Pradesh",
            userDetailsJSON: #"{"employee_code":"EMP_CON_003","employee_name":"Alex","email":"alex@datso.io","first_name":"Alex","last_name":"Doe"}"#
        )
    }
}
