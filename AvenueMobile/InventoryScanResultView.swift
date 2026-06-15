import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

#if os(macOS)
import AppKit
#endif

// MARK: - Cross-platform Color helpers

private extension Color {
    static var platformBackground: Color {
        #if canImport(UIKit)
        return Color(UIColor.systemBackground)
        #elseif os(macOS)
        return Color(NSColor.windowBackgroundColor)
        #else
        return Color.white
        #endif
    }

    static var platformCardStroke: Color {
        #if canImport(UIKit)
        return Color(UIColor.systemGray5)
        #elseif os(macOS)
        return Color(NSColor.separatorColor)
        #else
        return Color.gray.opacity(0.2)
        #endif
    }
}

private let isrBG = Color.white
private let isrText = Color(red: 0.2, green: 0.2, blue: 0.2)
private let isrMuted = Color(red: 0.47, green: 0.47, blue: 0.47)
private let isrBorder = Color(red: 0.93, green: 0.93, blue: 0.93)

// MARK: - Models

struct InventoryDetailsDTO: Decodable {
    let item_name: String
    let inventory_id: String
    let location: String
    let warehouse: String
    let calculated_available_quantity: Double
    let parsed_item_name: String?
}

struct InventoryLookupResponse: Decodable {
    let inventory_details: InventoryDetailsDTO
}

struct InventoryScanRoute: Hashable, Codable {
    let parsed_item_name: String
    let parsed_location: String
    let parsed_warehouse: String

    let request_line_id: String
    let item_name: String
    let requested_quantity: String
    let item_type: String
    let warehouse: String
    let location: String

    let request_id: String
    let project_name: String
    let property_name: String
    let engineer_id: String
    let engineer_name: String
    let employee_code: String
    let deli_date: String

    // optional extras sometimes passed around in RN flow
    var project_id: String? = nil
    var property_id: String? = nil
    var invoice_id: String? = nil
    var status: String? = nil
    var issued_request_id: String? = nil
    var child_request_id: String? = nil
}

// MARK: - API

enum InventoryAPI {
    static let base = URL(string: "https://test.datso.io")!

    static func lookup(parsedItem: String, loc: String, wh: String) async throws -> InventoryLookupResponse {
        var comps = URLComponents(string: base.appendingPathComponent("lookup/inventory").absoluteString)!
        comps.queryItems = [
            .init(name: "parsed_item_name", value: parsedItem),
            .init(name: "parsed_location", value: loc),
            .init(name: "parsed_warehouse", value: wh)
        ]

        let (data, resp) = try await URLSession.shared.data(from: comps.url!)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        return try JSONDecoder().decode(InventoryLookupResponse.self, from: data)
    }

    static func postIssueStockUp(
        requestId: String,
        engineerId: String,
        performedBy: String,
        itemName: String,
        requestedQuantity: Double,
        issuedQuantity: Double,
        location: String,
        warehouse: String,
        projectName: String?,
        propertyName: String?,
        projectId: String?,
        propertyId: String?,
        invoiceId: Int?,
        deliDate: String,
        itemType: String
    ) async throws -> [String: Any] {
        let url = base.appendingPathComponent("issue-stock-up")

        let payload: [String: Any?] = [
            "request_id": requestId,
            "engineer_id": engineerId,
            "performed_by": performedBy,
            "item_name": itemName,
            "requested_quantity": requestedQuantity,
            "issued_quantity": issuedQuantity,
            "location": location,
            "warehouse": warehouse,
            "project_name": projectName,
            "property_name": propertyName,
            "project_id": projectId,
            "property_id": propertyId,
            "invoice_id": invoiceId,
            "p_req_id": requestId,
            "deli_date": deliDate,
            "item_type": itemType
        ]

        let cleanPayload = payload.compactMapValues { $0 }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: cleanPayload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]

        guard (200..<300).contains(http.statusCode) else {
            let msg = (obj["detail"] as? String) ?? (obj["message"] as? String) ?? "Issue failed"
            throw NSError(domain: "IssueStockUp", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        return obj
    }

    static func postRaiseStock(
        requestId: String,
        engineerId: String,
        invoiceId: Int?,
        itemName: String,
        requestedQuantity: Double,
        warehouse: String,
        projectName: String,
        propertyName: String,
        deliDate: String,
        performedBy: String
    ) async throws -> [String: Any] {
        let url = base.appendingPathComponent("raise-stock")

        let payload: [String: Any?] = [
            "request_id": requestId,
            "engineer_id": engineerId,
            "invoice_id": invoiceId,
            "item_name": itemName,
            "requested_quantity": requestedQuantity,
            "warehouse": warehouse,
            "project_name": projectName,
            "property_name": propertyName,
            "deli_date": deliDate,
            "performed_by": performedBy
        ]

        let cleanPayload = payload.compactMapValues { $0 }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: cleanPayload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]

        guard (200..<300).contains(http.statusCode) else {
            let msg = (obj["detail"] as? String) ?? (obj["message"] as? String) ?? "Raise failed"
            throw NSError(domain: "RaiseStock", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        return obj
    }

    static func postRejectStock(
        requestId: String,
        itemName: String,
        warehouse: String,
        rejectedQuantity: Double,
        performedBy: String,
        rejectionReason: String
    ) async throws -> [String: Any] {
        let url = base.appendingPathComponent("reject-stock")

        let payload: [String: Any] = [
            "request_id": requestId,
            "item_name": itemName,
            "warehouse": warehouse,
            "rejected_quantity": rejectedQuantity,
            "performed_by": performedBy,
            "rejection_reason": rejectionReason
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]

        guard (200..<300).contains(http.statusCode) else {
            let msg = (obj["detail"] as? String) ?? (obj["message"] as? String) ?? "Reject failed"
            throw NSError(domain: "RejectStock", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        return obj
    }
}

// MARK: - View

struct InventoryScanResultView: View {
    let route: InventoryScanRoute

    @Environment(\.dismiss) private var dismiss

    @State private var loading = true
    @State private var errorMsg: String?
    @State private var inventory: InventoryLookupResponse?

    @State private var requestedQty: Double
    @State private var availableQty: Double = 0
    @State private var busy = false

    // Modals
    @State private var showIssueSheet = false
    @State private var issueQtyInput = ""

    @State private var showRaiseSheet = false
    @State private var raiseQtyInput = ""

    @State private var showRejectConfirm = false

    init(route: InventoryScanRoute) {
        self.route = route
        _requestedQty = State(initialValue: Double(route.requested_quantity) ?? 0)
    }

    var body: some View {
        ZStack {
            isrBG.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if loading {
                    VStack(spacing: 10) {
                        Spacer()
                        ProgressView()
                        Text("Fetching current stock...")
                            .foregroundStyle(isrMuted)
                        Spacer()
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            infoCard
                            qtySection
                            actionButtons
                        }
                        .padding(20)
                    }
                }
            }
        }
        .sheet(isPresented: $showIssueSheet) {
            quantitySheet(
                title: "Issue Quantity",
                value: $issueQtyInput,
                onCancel: { showIssueSheet = false },
                onConfirm: {
                    showIssueSheet = false
                    let qty = safeNum(issueQtyInput)
                    Task { await doIssue(qty: qty) }
                }
            )
        }
        .sheet(isPresented: $showRaiseSheet) {
            quantitySheet(
                title: "Raise Quantity",
                value: $raiseQtyInput,
                onCancel: { showRaiseSheet = false },
                onConfirm: {
                    showRaiseSheet = false
                    let qty = safeNum(raiseQtyInput)
                    Task { await doRaiseOnly(qty: qty) }
                }
            )
        }
        .alert("Confirm Reject", isPresented: $showRejectConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reject", role: .destructive) {
                Task { await doReject() }
            }
        } message: {
            Text("Are you sure you want to reject this request?")
        }
        .alert("Error", isPresented: Binding(
            get: { errorMsg != nil },
            set: { if !$0 { errorMsg = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMsg ?? "Unknown error")
        }
        .task {
            await fetchInventoryData()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.title3)
                    .foregroundStyle(isrText)
            }

            Spacer()

            Text("Inventory Action")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(isrText)

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "house")
                    .font(.title3)
                    .foregroundStyle(isrText)
            }
        }
        .padding(15)
        .background(.white)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isrBorder)
                .frame(height: 1)
        }
    }

    // MARK: - Main Cards

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(route.item_name.isEmpty ? route.parsed_item_name : route.item_name)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isrText)

            Rectangle()
                .fill(isrBorder)
                .frame(height: 1)

            infoRow(label: "Request ID", value: route.request_id)
            infoRow(label: "Project", value: route.project_name)
            infoRow(label: "Property", value: route.property_name)
            infoRow(label: "Warehouse", value: route.warehouse.isEmpty ? route.parsed_warehouse : route.warehouse)
            infoRow(label: "Location", value: route.location.isEmpty ? route.parsed_location : route.location)
        }
        .padding(20)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isrBorder, lineWidth: 1)
        )
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text("\(label):")
                .foregroundStyle(isrMuted)
                .frame(width: 110, alignment: .leading)

            Text(value.isEmpty ? "—" : value)
                .foregroundStyle(isrText)

            Spacer()
        }
        .font(.system(size: 11, weight: .medium))
    }

    private var qtySection: some View {
        HStack(spacing: 10) {
            qtyBox(
                title: "Requested",
                value: trimZero(requestedQty),
                color: Color(red: 245/255, green: 158/255, blue: 11/255)
            )

            qtyBox(
                title: "Available",
                value: trimZero(availableQty),
                color: Color(red: 119/255, green: 179/255, blue: 84/255)
            )
        }
    }

    private func qtyBox(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Color.gray)

            Text(value)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(15)
        .background(Color(red: 249/255, green: 249/255, blue: 249/255))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Actions

    @ViewBuilder
    private var actionButtons: some View {
        if requestedQty <= 0 {
            VStack {
                Text("Transaction Completed")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(red: 19/255, green: 106/255, blue: 58/255))
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(Color(red: 234/255, green: 246/255, blue: 238/255))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            HStack(spacing: 10) {
                actionButton(
                    title: busy ? "Please wait…" : "Issue",
                    color: busy ? .gray : Color(red: 119/255, green: 179/255, blue: 84/255),
                    disabled: busy
                ) {
                    let maxIssue = min(requestedQty, availableQty)
                    issueQtyInput = trimZero(maxIssue)
                    showIssueSheet = true
                }

                if requestedQty > availableQty {
                    actionButton(
                        title: busy ? "Please wait…" : "Raise",
                        color: busy ? .gray : Color(red: 37/255, green: 137/255, blue: 245/255),
                        disabled: busy
                    ) {
                        let diff = requestedQty - availableQty
                        raiseQtyInput = trimZero(diff)
                        showRaiseSheet = true
                    }
                }

                actionButton(
                    title: busy ? "Please wait…" : "Reject",
                    color: busy ? .gray : Color(red: 189/255, green: 57/255, blue: 53/255),
                    disabled: busy
                ) {
                    showRejectConfirm = true
                }
            }
        }
    }

    private func actionButton(title: String, color: Color, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .disabled(disabled)
    }

    // MARK: - Quantity Sheet

    private func quantitySheet(
        title: String,
        value: Binding<String>,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) -> some View {
        NavigationStack {
            VStack(spacing: 20) {
                TextField("Quantity", text: value)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 18))
                    .padding(10)
                    .background(.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
                    .padding(.horizontal, 20)

                HStack(spacing: 10) {
                    Button("Cancel", action: onCancel)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.gray)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    Button("Confirm", action: onConfirm)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.black)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .padding(.horizontal, 20)

                Spacer()
            }
            .padding(.top, 30)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Networking / Actions

    private func fetchInventoryData() async {
        await MainActor.run {
            loading = true
        }

        do {
            let result = try await InventoryAPI.lookup(
                parsedItem: route.parsed_item_name,
                loc: route.parsed_location,
                wh: route.parsed_warehouse
            )

            await MainActor.run {
                inventory = result
                availableQty = safeNum(result.inventory_details.calculated_available_quantity)
                loading = false
            }
        } catch {
            await MainActor.run {
                availableQty = 0
                loading = false
                errorMsg = "Failed to fetch current stock levels."
            }
        }
    }

    private func doIssue(qty: Double) async {
        guard !busy else { return }

        await MainActor.run { busy = true }
        defer { Task { @MainActor in busy = false } }

        do {
            let remainder = max(requestedQty - qty, 0)

            _ = try await InventoryAPI.postIssueStockUp(
                requestId: route.request_id,
                engineerId: route.engineer_id.isEmpty ? (route.employee_code.isEmpty ? "NA" : route.employee_code) : route.engineer_id,
                performedBy: route.employee_code.isEmpty ? "NA" : route.employee_code,
                itemName: route.item_name.trimmingCharacters(in: .whitespacesAndNewlines),
                requestedQuantity: requestedQty,
                issuedQuantity: qty,
                location: (route.location.isEmpty ? route.parsed_location : route.location),
                warehouse: (route.warehouse.isEmpty ? route.parsed_warehouse : route.warehouse),
                projectName: route.project_name.isEmpty ? nil : route.project_name,
                propertyName: route.property_name.isEmpty ? nil : route.property_name,
                projectId: route.project_id,
                propertyId: route.property_id,
                invoiceId: Int(route.invoice_id ?? ""),
                deliDate: route.deli_date,
                itemType: route.item_type.isEmpty ? "general" : route.item_type
            )

            if remainder > 0 {
                _ = try await InventoryAPI.postRaiseStock(
                    requestId: route.request_id,
                    engineerId: route.engineer_id.isEmpty ? (route.employee_code.isEmpty ? "NA" : route.employee_code) : route.engineer_id,
                    invoiceId: Int(route.invoice_id ?? ""),
                    itemName: route.item_name.trimmingCharacters(in: .whitespacesAndNewlines),
                    requestedQuantity: remainder,
                    warehouse: (route.warehouse.isEmpty ? route.parsed_warehouse : route.warehouse),
                    projectName: route.project_name,
                    propertyName: route.property_name,
                    deliDate: route.deli_date,
                    performedBy: route.employee_code.isEmpty ? "NA" : route.employee_code
                )
            }

            await MainActor.run {
                requestedQty = 0
            }

            dismiss()
        } catch {
            await MainActor.run {
                errorMsg = error.localizedDescription
            }
        }
    }

    private func doRaiseOnly(qty: Double) async {
        guard !busy else { return }

        await MainActor.run { busy = true }
        defer { Task { @MainActor in busy = false } }

        do {
            _ = try await InventoryAPI.postRaiseStock(
                requestId: route.request_id,
                engineerId: route.engineer_id.isEmpty ? (route.employee_code.isEmpty ? "NA" : route.employee_code) : route.engineer_id,
                invoiceId: Int(route.invoice_id ?? ""),
                itemName: route.item_name.trimmingCharacters(in: .whitespacesAndNewlines),
                requestedQuantity: qty,
                warehouse: (route.warehouse.isEmpty ? route.parsed_warehouse : route.warehouse),
                projectName: route.project_name,
                propertyName: route.property_name,
                deliDate: route.deli_date,
                performedBy: route.employee_code.isEmpty ? "NA" : route.employee_code
            )

            dismiss()
        } catch {
            await MainActor.run {
                errorMsg = error.localizedDescription
            }
        }
    }

    private func doReject() async {
        guard !busy else { return }

        await MainActor.run { busy = true }
        defer { Task { @MainActor in busy = false } }

        do {
            _ = try await InventoryAPI.postRejectStock(
                requestId: route.request_id,
                itemName: route.item_name.trimmingCharacters(in: .whitespacesAndNewlines),
                warehouse: (route.warehouse.isEmpty ? route.parsed_warehouse : route.warehouse),
                rejectedQuantity: requestedQty,
                performedBy: route.employee_code.isEmpty ? "NA" : route.employee_code,
                rejectionReason: "Insufficient stock"
            )

            await MainActor.run {
                requestedQty = 0
            }

            dismiss()
        } catch {
            await MainActor.run {
                errorMsg = error.localizedDescription
            }
        }
    }

    // MARK: - Utils

    private func safeNum(_ v: String, fallback: Double = 0) -> Double {
        Double(v) ?? fallback
    }

    private func safeNum(_ v: Double, fallback: Double = 0) -> Double {
        v
    }

    private func trimZero(_ v: Double) -> String {
        if v.rounded(.down) == v {
            return String(Int(v))
        }
        return String(format: "%.2f", v)
    }
}

// MARK: - Preview

struct InventoryScanResultView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            InventoryScanResultView(
                route: .init(
                    parsed_item_name: "steel rod 12mm",
                    parsed_location: "Block A",
                    parsed_warehouse: "Central",
                    request_line_id: "123",
                    item_name: "Steel Rod 12mm",
                    requested_quantity: "10",
                    item_type: "general",
                    warehouse: "Central",
                    location: "Block A",
                    request_id: "REQ_001",
                    project_name: "Project A",
                    property_name: "Villa 12",
                    engineer_id: "EMP_222",
                    engineer_name: "Ravi",
                    employee_code: "EMP_007",
                    deli_date: "2025-10-25T00:00:00Z",
                    project_id: nil,
                    property_id: nil,
                    invoice_id: nil,
                    status: nil,
                    issued_request_id: nil,
                    child_request_id: nil
                )
            )
        }
    }
}
