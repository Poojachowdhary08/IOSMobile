// PropertyChatsWrapperView.swift
// Thin wrapper that decodes RN-like params and launches full-screen chat.

import SwiftUI

public typealias JSONDict = [String: Any]

struct PropertyChatsWrapperView: View {
    private let propertyId: String?
    private let projectId: String?
    private let userTuple: (code: String, first: String, last: String?, email: String)?

    init(propertyId: String?, projectId: String?, userDetailsEncodedJSON: String?) {
        self.propertyId = propertyId
        self.projectId = projectId
        self.userTuple = PropertyChatsWrapperView.decodeUserTuple(from: userDetailsEncodedJSON)
    }

    init(params: [String: Any]) {
        func firstString(_ val: Any?) -> String? {
            if let s = val as? String { return s }
            if let arr = val as? [String], let s = arr.first { return s }
            return nil
        }
        let pId = firstString(params["propertyId"])
        let prId = firstString(params["projectId"])
        let raw = firstString(params["userDetails"])
        self.init(propertyId: pId, projectId: prId, userDetailsEncodedJSON: raw)
    }

    init(url: URL) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q: [String: String] = comps?.queryItems?.reduce(into: [:]) { $0[$1.name] = $1.value } ?? [:]
        self.init(propertyId: q["propertyId"], projectId: q["projectId"], userDetailsEncodedJSON: q["userDetails"])
    }

    var body: some View {
        Group {
            if let pid = propertyId, let proj = projectId, let u = userTuple {
                // Build the expected ChatUserDetails type for PropertyChatsView
                let details = ChatUserDetails(
                    employee_code: u.code,
                    first_name: u.first,
                    last_name: u.last,
                    email: u.email
                )
                // Full-screen chat
                PropertyChatsView(
                    propertyId: pid,
                    projectId: proj,
                    userDetails: details
                )
                .navigationBarBackButtonHidden(true)
                .ignoresSafeArea(edges: .bottom)
            } else {
                MissingParamsView(propertyId: propertyId, projectId: projectId, hasUser: userTuple != nil)
            }
        }
    }

    // Moved inside the type to avoid lookup issues.
    private static func decodeUserTuple(from encoded: String?) -> (String, String, String?, String)? {
        guard let encoded, !encoded.isEmpty else { return nil }
        let decoded = encoded.removingPercentEncoding ?? encoded
        guard let data = decoded.data(using: .utf8) else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let code = (obj["employee_code"] as? String) ?? ""
        let first = (obj["first_name"] as? String) ?? (obj["employee_name"] as? String) ?? ""
        let last: String? = obj["last_name"] as? String
        let email = (obj["email"] as? String) ?? ""
        guard !code.isEmpty, !first.isEmpty else { return nil }
        return (code, first, last, email)
    }
}

private struct MissingParamsView: View {
    let propertyId: String?
    let projectId: String?
    let hasUser: Bool

    var body: some View {
        VStack(spacing: 10) {
            Text("Missing propertyId, userDetails, or projectId")
                .font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                Text("• propertyId: \(propertyId ?? "<nil>")")
                Text("• projectId: \(projectId ?? "<nil>")")
                Text("• userDetails: \(hasUser ? "present" : "<nil>")")
            }
            .font(.subheadline)
            .foregroundColor(.secondary)
        }
        .padding()
    }
}

#Preview {
    NavigationStack {
        PropertyChatsWrapperView(
            propertyId: "PROP_001",
            projectId: "PROJ_001",
            userDetailsEncodedJSON: #"{"employee_code":"EMP_007","first_name":"Jaswanth","email":"j@x.com"}"#
        )
    }
}
