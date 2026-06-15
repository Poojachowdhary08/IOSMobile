import SwiftUI

#if os(iOS)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

private extension Color {
    static var appGroupedBG: Color {
        #if os(iOS)
        return Color(UIColor.systemGroupedBackground)
        #else
        return Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var appCardBG: Color {
        #if os(iOS)
        return Color(UIColor.secondarySystemBackground)
        #else
        return Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

struct TWUserDetails: Codable, Hashable {
    let employee_code: String?
    let first_name: String?
    let last_name: String?
    let email: String?

    var fullName: String {
        let f = first_name ?? ""
        let l = (last_name ?? "").isEmpty ? "" : " \(last_name!)"
        return (f + l).trimmingCharacters(in: .whitespaces)
    }
}

struct TaskWorkflowWrapperView: View {
    @Environment(\.dismiss) private var dismiss

    private let propertyId: String
    private let userDetails: TWUserDetails?
    private let onHome: (() -> Void)?

    init(
        propertyId: String,
        userDetails: TWUserDetails?,
        onHome: (() -> Void)? = nil
    ) {
        self.propertyId = propertyId
        self.userDetails = userDetails
        self.onHome = onHome
    }

    init(
        propertyId: String?,
        userDetailsEncodedJSON: String?,
        onHome: (() -> Void)? = nil
    ) {
        self.propertyId = propertyId ?? ""
        self.userDetails = TaskWorkflowWrapperView.decodeUserDetails(from: userDetailsEncodedJSON)
        self.onHome = onHome
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .background(Color.appGroupedBG)
        #if os(iOS)
        .navigationBarHidden(true)
        #endif
    }

    private var header: some View {
        HStack {
            Button(action: { dismiss() }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.primary)
            }

            Text("Task Workflow")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(red: 0.11, green: 0.21, blue: 0.34))

            Spacer()

            Button(action: { onHome?() }) {
                Image(systemName: "house.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color(red: 0.35, green: 0.35, blue: 0.36))
            }
        }
        .padding(16)
        .background(Color.white)
        .overlay(Divider(), alignment: .bottom)
    }

    private var content: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white, lineWidth: 2)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 2, x: 0, y: 1)

            TaskWorkflowView(
                propertyId: propertyId,
                userDetailsJSON: makeUserDetailsJSON()
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .background(
                Color.appCardBG
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            )
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func makeUserDetailsJSON() -> String? {
        guard let userDetails else { return nil }
        var obj: [String: String] = [:]
        if let v = userDetails.email,      !v.isEmpty { obj["email"]      = v }
        if let v = userDetails.first_name, !v.isEmpty { obj["first_name"] = v }
        if let v = userDetails.last_name,  !v.isEmpty { obj["last_name"]  = v }
        if let v = userDetails.employee_code, !v.isEmpty { obj["employee_code"] = v }
        guard !obj.isEmpty else { return nil }
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return nil
    }
}

private extension TaskWorkflowWrapperView {
    static func decodeUserDetails(from encoded: String?) -> TWUserDetails? {
        guard let encoded else { return nil }
        guard let decoded = encoded.removingPercentEncoding else { return nil }
        guard let data = decoded.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(TWUserDetails.self, from: data)
    }
}

#Preview {
    NavigationStack {
        TaskWorkflowWrapperView(
            propertyId: "LAK_RES_001_LuxuryVilla",
            userDetails: TWUserDetails(
                employee_code: "EMP001",
                first_name: "Jaswanth",
                last_name: "D",
                email: "j@x.com"
            ),
            onHome: { }
        )
    }
}
