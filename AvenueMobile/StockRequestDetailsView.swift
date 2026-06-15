import SwiftUI
import AVFoundation

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Cross-platform color helpers

private var sysGray5: Color {
    #if canImport(UIKit)
    Color(UIColor.systemGray5)
    #else
    Color.gray.opacity(0.25)
    #endif
}

private var sysGray6: Color {
    #if canImport(UIKit)
    Color(UIColor.systemGray6)
    #else
    Color.gray.opacity(0.15)
    #endif
}

private let BRAND_BLUE = Color(red: 47/255, green: 128/255, blue: 237/255)
private let BG = Color(red: 246/255, green: 247/255, blue: 251/255)
private let TEXT = Color(red: 15/255, green: 23/255, blue: 42/255)
private let MUTED = Color(red: 100/255, green: 116/255, blue: 139/255)
private let BORDER = Color(red: 229/255, green: 231/255, blue: 235/255)

// MARK: - Flexible decode helpers

private extension KeyedDecodingContainer {
    func decodeFlexibleString(forKey key: Key) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            if value.rounded(.down) == value {
                return String(Int(value))
            }
            return String(value)
        }
        if let value = try? decodeIfPresent(Bool.self, forKey: key) {
            return value ? "true" : "false"
        }
        return nil
    }

    func decodeFlexibleDouble(forKey key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return Double(value)
        }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return Double(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    func decodeFlexibleInt(forKey key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return Int(value)
        }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }
}

// MARK: - Hidden NavLink

struct HiddenNavLink<Destination: View>: View {
    @Binding var isActive: Bool
    let destination: Destination

    init(isActive: Binding<Bool>, @ViewBuilder destination: () -> Destination) {
        self._isActive = isActive
        self.destination = destination()
    }

    var body: some View {
        NavigationLink(isActive: $isActive) {
            destination
        } label: {
            EmptyView()
        }
    }
}

// MARK: - Models

struct RequestLine: Identifiable, Hashable {
    var id: String { String(request_line_id) }

    let request_line_id: Int
    let item_name: String
    let requested_quantity: Double
    let warehouse: String
    let status: String
    let item_type: String
    let invoice_id: String?
    let location: String?
    let issued_quantity: Double?
    let remaining_quantity: Double?
}

struct TransactionRow: Identifiable, Hashable, Decodable {
    var id: String { transaction_request_id }

    let transaction_request_id: String
    let parent_request_id: String?
    let status: String
    let item_name: String
    let warehouse: String?
    let transaction_quantity: Double
    let created_at: String?
    let issued_on: String?

    private enum CodingKeys: String, CodingKey {
        case transaction_request_id
        case parent_request_id
        case status
        case item_name
        case warehouse
        case transaction_quantity
        case created_at
        case issued_on
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        self.transaction_request_id = c.decodeFlexibleString(forKey: .transaction_request_id) ?? ""
        self.parent_request_id = c.decodeFlexibleString(forKey: .parent_request_id)
        self.status = c.decodeFlexibleString(forKey: .status) ?? ""
        self.item_name = c.decodeFlexibleString(forKey: .item_name) ?? ""
        self.warehouse = c.decodeFlexibleString(forKey: .warehouse)
        self.transaction_quantity = c.decodeFlexibleDouble(forKey: .transaction_quantity) ?? 0
        self.created_at = c.decodeFlexibleString(forKey: .created_at)
        self.issued_on = c.decodeFlexibleString(forKey: .issued_on)
    }
}

struct MovementLog: Identifiable, Hashable, Decodable {
    var id: String { String(log_id) }

    let log_id: Int
    let batch_id: String?
    let item_name: String?
    let issued_quantity: Double?
    let issued_to: String?
    let issued_by: String?
    let issued_to_name: String?
    let issued_by_name: String?
    let issued_on: String?
    let location: String?
    let warehouse: String?
    let request_id: String?
    let movement_type: String?
    let ref_request_id: String?

    private enum CodingKeys: String, CodingKey {
        case log_id
        case batch_id
        case item_name
        case issued_quantity
        case issued_to
        case issued_by
        case issued_to_name
        case issued_by_name
        case issued_on
        case location
        case warehouse
        case request_id
        case movement_type
        case ref_request_id
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        self.log_id = c.decodeFlexibleInt(forKey: .log_id) ?? 0
        self.batch_id = c.decodeFlexibleString(forKey: .batch_id)
        self.item_name = c.decodeFlexibleString(forKey: .item_name)
        self.issued_quantity = c.decodeFlexibleDouble(forKey: .issued_quantity)
        self.issued_to = c.decodeFlexibleString(forKey: .issued_to)
        self.issued_by = c.decodeFlexibleString(forKey: .issued_by)
        self.issued_to_name = c.decodeFlexibleString(forKey: .issued_to_name)
        self.issued_by_name = c.decodeFlexibleString(forKey: .issued_by_name)
        self.issued_on = c.decodeFlexibleString(forKey: .issued_on)
        self.location = c.decodeFlexibleString(forKey: .location)
        self.warehouse = c.decodeFlexibleString(forKey: .warehouse)
        self.request_id = c.decodeFlexibleString(forKey: .request_id)
        self.movement_type = c.decodeFlexibleString(forKey: .movement_type)
        self.ref_request_id = c.decodeFlexibleString(forKey: .ref_request_id)
    }
}

struct ApiHeader: Hashable, Decodable {
    let request_id: String?
    let parent_request_id: String?
    let engineer_id: String?
    let engineer_name: String?
    let project_name: String?
    let property_name: String?
    let deli_date: String?
    let schedule_id: String?
    let phase_name: String?
    let line_count: Int?
    let transaction_count: Int?
    let master_status: String?
    let total_requested: Double?
    let total_issued: Double?
    let total_remaining: Double?
    let total_returned: Double?
    let total_used: Double?

    private enum CodingKeys: String, CodingKey {
        case request_id
        case parent_request_id
        case engineer_id
        case engineer_name
        case project_name
        case property_name
        case deli_date
        case schedule_id
        case phase_name
        case line_count
        case transaction_count
        case master_status
        case total_requested
        case total_issued
        case total_remaining
        case total_returned
        case total_used
    }

    init(
        request_id: String?,
        parent_request_id: String?,
        engineer_id: String?,
        engineer_name: String?,
        project_name: String?,
        property_name: String?,
        deli_date: String?,
        schedule_id: String?,
        phase_name: String?,
        line_count: Int?,
        transaction_count: Int?,
        master_status: String?,
        total_requested: Double?,
        total_issued: Double?,
        total_remaining: Double?,
        total_returned: Double?,
        total_used: Double?
    ) {
        self.request_id = request_id
        self.parent_request_id = parent_request_id
        self.engineer_id = engineer_id
        self.engineer_name = engineer_name
        self.project_name = project_name
        self.property_name = property_name
        self.deli_date = deli_date
        self.schedule_id = schedule_id
        self.phase_name = phase_name
        self.line_count = line_count
        self.transaction_count = transaction_count
        self.master_status = master_status
        self.total_requested = total_requested
        self.total_issued = total_issued
        self.total_remaining = total_remaining
        self.total_returned = total_returned
        self.total_used = total_used
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        self.request_id = c.decodeFlexibleString(forKey: .request_id)
        self.parent_request_id = c.decodeFlexibleString(forKey: .parent_request_id)
        self.engineer_id = c.decodeFlexibleString(forKey: .engineer_id)
        self.engineer_name = c.decodeFlexibleString(forKey: .engineer_name)
        self.project_name = c.decodeFlexibleString(forKey: .project_name)
        self.property_name = c.decodeFlexibleString(forKey: .property_name)
        self.deli_date = c.decodeFlexibleString(forKey: .deli_date)
        self.schedule_id = c.decodeFlexibleString(forKey: .schedule_id)
        self.phase_name = c.decodeFlexibleString(forKey: .phase_name)
        self.line_count = c.decodeFlexibleInt(forKey: .line_count)
        self.transaction_count = c.decodeFlexibleInt(forKey: .transaction_count)
        self.master_status = c.decodeFlexibleString(forKey: .master_status)
        self.total_requested = c.decodeFlexibleDouble(forKey: .total_requested)
        self.total_issued = c.decodeFlexibleDouble(forKey: .total_issued)
        self.total_remaining = c.decodeFlexibleDouble(forKey: .total_remaining)
        self.total_returned = c.decodeFlexibleDouble(forKey: .total_returned)
        self.total_used = c.decodeFlexibleDouble(forKey: .total_used)
    }
}

private struct StockRequestDetailsResponse: Decodable {
    let success: Bool?
    let header: ApiHeader?
    let lines: [RequestLineResponse]?
    let transactions: [TransactionRow]?
    let logs_by_transaction: [String: [MovementLog]]?

    struct RequestLineResponse: Decodable {
        let request_line_id: Int
        let item_name: String
        let requested_quantity: Double
        let warehouse: String
        let status: String
        let item_type: String
        let invoice_id: String?
        let location: String?
        let issued_quantity: Double?
        let remaining_quantity: Double?

        private enum CodingKeys: String, CodingKey {
            case request_line_id
            case item_name
            case requested_quantity
            case warehouse
            case status
            case item_type
            case invoice_id
            case location
            case issued_quantity
            case remaining_quantity
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)

            self.request_line_id = c.decodeFlexibleInt(forKey: .request_line_id) ?? 0
            self.item_name = c.decodeFlexibleString(forKey: .item_name) ?? ""
            self.requested_quantity = c.decodeFlexibleDouble(forKey: .requested_quantity) ?? 0
            self.warehouse = c.decodeFlexibleString(forKey: .warehouse) ?? ""
            self.status = c.decodeFlexibleString(forKey: .status) ?? ""
            self.item_type = c.decodeFlexibleString(forKey: .item_type) ?? "general"
            self.invoice_id = c.decodeFlexibleString(forKey: .invoice_id)
            self.location = c.decodeFlexibleString(forKey: .location)
            self.issued_quantity = c.decodeFlexibleDouble(forKey: .issued_quantity)
            self.remaining_quantity = c.decodeFlexibleDouble(forKey: .remaining_quantity)
        }
    }
}

// NOTE: InventoryScanRoute is defined in InventoryScanResultView.swift and reused here.

// MARK: - API

fileprivate enum RequestDetailsAPI {
    static let base = URL(string: "https://test.datso.io")!

    struct Payload {
        let header: ApiHeader?
        let lines: [RequestLine]
        let transactions: [TransactionRow]
        let logsByTransaction: [String: [MovementLog]]
    }

    static func fetch(requestId: String) async throws -> Payload {
        let safeId = requestId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? requestId
        let url = base.appendingPathComponent("request-inventory/\(safeId)")

        let (data, resp) = try await URLSession.shared.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        do {
            let decoded = try JSONDecoder().decode(StockRequestDetailsResponse.self, from: data)

            let mappedLines: [RequestLine] = (decoded.lines ?? []).map { line in
                RequestLine(
                    request_line_id: line.request_line_id,
                    item_name: line.item_name,
                    requested_quantity: line.requested_quantity,
                    warehouse: line.warehouse,
                    status: line.status,
                    item_type: line.item_type,
                    invoice_id: line.invoice_id,
                    location: line.location,
                    issued_quantity: line.issued_quantity,
                    remaining_quantity: line.remaining_quantity
                )
            }

            return Payload(
                header: decoded.header,
                lines: mappedLines,
                transactions: decoded.transactions ?? [],
                logsByTransaction: decoded.logs_by_transaction ?? [:]
            )
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? "Unable to read response body"
            print("❌ request-inventory decode failed")
            print("❌ URL: \(url.absoluteString)")
            print("❌ Error: \(error)")
            print("❌ Raw JSON: \(raw)")
            throw error
        }
    }

    static func lookup(parsedItem: String, loc: String, wh: String) async throws -> [String: Any] {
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

        let obj = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        return obj ?? [:]
    }

    static func returnStock(
        issuedRequestId: String,
        engineerId: String,
        performedBy: String,
        itemName: String,
        returnQuantity: Double,
        location: String,
        warehouse: String,
        projectName: String,
        propertyName: String
    ) async throws -> [String: Any] {
        let url = base.appendingPathComponent("return-stock")

        let payload: [String: Any] = [
            "issued_request_id": issuedRequestId,
            "engineer_id": engineerId.isEmpty ? "NA" : engineerId,
            "performed_by": performedBy,
            "item_name": itemName,
            "return_quantity": returnQuantity,
            "location": location,
            "warehouse": warehouse,
            "project_name": projectName,
            "property_name": propertyName,
            "reason": "Returned from app"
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
            let msg = (obj["detail"] as? String) ?? (obj["message"] as? String) ?? "Return failed"
            throw NSError(domain: "ReturnStock", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        return obj
    }
}

// MARK: - QR Scanner

#if canImport(UIKit)
final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let onCode: (String) -> Void
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    init(onCode: @escaping (String) -> Void) {
        self.onCode = onCode
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device)
        else { return }

        if session.canAddInput(input) { session.addInput(input) }

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) { session.addOutput(output) }
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        self.previewLayer = preview

        session.startRunning()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning { session.stopRunning() }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              obj.type == .qr,
              let str = obj.stringValue
        else { return }

        onCode(str)
    }
}

struct QRScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        ScannerViewController(onCode: onCode)
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}
#else
struct QRScannerView: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("QR scanning is available on iOS.")
                .font(.headline)

            Text("This platform does not support the camera scanner.")
                .foregroundStyle(.secondary)

            Button("Close") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
#endif

// MARK: - Helpers

fileprivate func prettyLabel(_ v: String?) -> String {
    (v ?? "")
        .replacingOccurrences(of: "_", with: " ")
        .replacingOccurrences(of: "-", with: " ")
        .split(whereSeparator: \.isWhitespace)
        .joined(separator: " ")
}

fileprivate func normStrict(_ v: String?) -> String {
    let raw = (v ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
        .replacingOccurrences(of: "_", with: " ")
        .replacingOccurrences(of: "-", with: " ")

    let filtered = raw.map { ch in
        ch.isLetter || ch.isNumber || ch.isWhitespace ? ch : " "
    }

    return String(filtered)
        .split(whereSeparator: \.isWhitespace)
        .joined(separator: " ")
}

fileprivate func normWarehouse(_ v: String?) -> String {
    let s = (v ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let digits = s.filter { $0.isNumber }
    if !digits.isEmpty { return String(digits) }
    return s.replacingOccurrences(of: "_", with: "")
        .replacingOccurrences(of: " ", with: "")
        .replacingOccurrences(of: "-", with: "")
}

fileprivate func safeNum(_ v: Double?, fallback: Double = 0) -> Double {
    v ?? fallback
}

fileprivate func formatDateOnly(_ raw: String?) -> String {
    guard let raw, !raw.isEmpty else { return "—" }

    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

    let iso2 = ISO8601DateFormatter()
    iso2.formatOptions = [.withInternetDateTime]

    if let d = iso.date(from: raw) ?? iso2.date(from: raw) {
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_GB")
        out.dateFormat = "dd/MM/yyyy"
        return out.string(from: d)
    }

    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    if let d = df.date(from: raw) {
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_GB")
        out.dateFormat = "dd/MM/yyyy"
        return out.string(from: d)
    }

    return raw
}

fileprivate func formatDateTime(_ raw: String?) -> String {
    guard let raw, !raw.isEmpty else { return "—" }

    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

    let iso2 = ISO8601DateFormatter()
    iso2.formatOptions = [.withInternetDateTime]

    if let d = iso.date(from: raw) ?? iso2.date(from: raw) {
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_GB")
        out.dateFormat = "dd/MM/yyyy, HH:mm"
        return out.string(from: d)
    }

    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    if let d = df.date(from: raw) {
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_GB")
        out.dateFormat = "dd/MM/yyyy, HH:mm"
        return out.string(from: d)
    }

    return raw
}

fileprivate func getStatusStyle(_ status: String) -> (bg: Color, fg: Color) {
    switch status.lowercased() {
    case "requested":
        return (Color(red: 0.92, green: 0.965, blue: 0.933), Color(red: 0.075, green: 0.416, blue: 0.227))
    case "raised":
        return (Color(red: 0.91, green: 0.94, blue: 0.996), Color(red: 0.118, green: 0.227, blue: 0.541))
    case "issued":
        return (Color(red: 1.0, green: 0.95, blue: 0.90), Color(red: 0.69, green: 0.35, blue: 0.094))
    case "partially_issued":
        return (Color(red: 1.0, green: 0.968, blue: 0.929), Color(red: 0.604, green: 0.204, blue: 0.071))
    case "returned":
        return (Color(red: 0.933, green: 0.949, blue: 1.0), Color(red: 0.216, green: 0.188, blue: 0.639))
    case "rejected":
        return (Color(red: 0.988, green: 0.922, blue: 0.925), Color(red: 0.557, green: 0.106, blue: 0.106))
    default:
        return (Color(red: 0.945, green: 0.949, blue: 0.957), Color(red: 0.18, green: 0.18, blue: 0.18))
    }
}

fileprivate func getStatusAccent(_ status: String) -> Color {
    switch status.lowercased() {
    case "requested": return .green
    case "raised": return .blue
    case "issued": return .orange
    case "partially_issued": return .yellow
    case "returned": return .indigo
    case "rejected": return .red
    default: return .purple
    }
}

fileprivate func isIssuedLike(_ status: String) -> Bool {
    let s = status.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    return s == "issued" || s == "partially_issued"
}

fileprivate func computeReturnableForIssuedTx(
    issuedTxId: String,
    logsByTx: [String: [MovementLog]]
) -> (issuedTotal: Double, returnedTotal: Double, remainingReturnable: Double) {
    let issuedLogs = logsByTx[issuedTxId] ?? []

    let issuedTotal = issuedLogs
        .filter { ($0.movement_type ?? "").uppercased() == "ISSUE" }
        .reduce(0) { $0 + safeNum($1.issued_quantity) }

    var returnedTotal: Double = 0

    for (_, logs) in logsByTx {
        for log in logs {
            let mt = (log.movement_type ?? "").uppercased()
            let ref = (log.ref_request_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if mt == "RETURN", ref == issuedTxId {
                returnedTotal += safeNum(log.issued_quantity)
            }
        }
    }

    return (issuedTotal, returnedTotal, max(issuedTotal - returnedTotal, 0))
}

// MARK: - Small reusable views

private struct ChipView: View {
    let icon: String
    let label: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(Color(red: 71/255, green: 85/255, blue: 105/255))

            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color(red: 71/255, green: 85/255, blue: 105/255))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color(red: 248/255, green: 250/255, blue: 252/255)))
        .overlay(Capsule().stroke(BORDER, lineWidth: 1))
    }
}

private struct KpiItemView: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(MUTED)

            Text(value)
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(TEXT)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SectionTabsView: View {
    @Binding var active: StockRequestDetailsView.TabType

    var body: some View {
        HStack(spacing: 10) {
            tabButton(icon: "list.bullet", title: "Items", value: .items)
            tabButton(icon: "arrow.left.arrow.right", title: "Transactions", value: .transactions)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func tabButton(icon: String, title: String, value: StockRequestDetailsView.TabType) -> some View {
        let isActive = active == value

        Button {
            active = value
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                Text(title)
                    .font(.subheadline.weight(.bold))
            }
            .foregroundStyle(isActive ? TEXT : Color.gray)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isActive ? BRAND_BLUE.opacity(0.10) : .white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isActive ? BRAND_BLUE.opacity(0.35) : BORDER, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Main View

struct StockRequestDetailsView: View {
    enum TabType {
        case items
        case transactions
    }

    let requestId: String
    let projectName: String
    let propertyName: String
    let engineerName: String
    let deliDate: String
    let employeeCode: String?

    @Environment(\.dismiss) private var dismiss

    @State private var lines: [RequestLine] = []
    @State private var transactions: [TransactionRow] = []
    @State private var logsByTx: [String: [MovementLog]] = [:]
    @State private var meta: ApiHeader = ApiHeader(
        request_id: nil,
        parent_request_id: nil,
        engineer_id: nil,
        engineer_name: nil,
        project_name: nil,
        property_name: nil,
        deli_date: nil,
        schedule_id: nil,
        phase_name: nil,
        line_count: nil,
        transaction_count: nil,
        master_status: nil,
        total_requested: nil,
        total_issued: nil,
        total_remaining: nil,
        total_returned: nil,
        total_used: nil
    )

    @State private var loading = true
    @State private var errorMsg: String?
    @State private var activeTab: TabType = .items

    @State private var showScanner = false
    @State private var activeLineItem: RequestLine?

    @State private var qrErrorVisible = false
    @State private var qrErrorMessage = ""

    @State private var navigateToScan = false
    @State private var scanRouteParams: InventoryScanRoute?

    @State private var expandedTxId: String?

    @State private var returnModalVisible = false
    @State private var returnQtyInput = ""
    @State private var returnBusy = false
    @State private var activeReturnTx: TransactionRow?
    @State private var activeReturnMax: Double = 0

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                metaCard
                SectionTabsView(active: $activeTab)

                if loading {
                    VStack(spacing: 10) {
                        Spacer()
                        ProgressView()
                        Text("Loading request…")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(MUTED)
                        Spacer()
                    }
                } else if let errorMsg {
                    VStack(spacing: 10) {
                        Spacer()
                        Text("Error")
                            .font(.headline)
                        Text(errorMsg)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Button("Retry") {
                            Task { await load(true) }
                        }
                        .buttonStyle(.borderedProminent)

                        Spacer()
                    }
                    .padding()
                } else {
                    content
                }
            }

            if qrErrorVisible {
                qrErrorDialog
            }

            if returnModalVisible {
                returnDialog
            }

            HiddenNavLink(isActive: $navigateToScan) {
                Group {
                    if let params = scanRouteParams {
                        InventoryScanResultView(route: params)
                    } else {
                        Text("").hidden()
                    }
                }
            }
            .hidden()
        }
        .navigationBarBackButtonHidden(true)
        .sheet(isPresented: $showScanner) {
            QRScannerView { code in
                showScanner = false
                Task { await handleScanned(code: code) }
            }
            .ignoresSafeArea()
        }
        .task { await load(false) }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.white)
                        .frame(width: 40, height: 40)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BORDER, lineWidth: 1))
                    Image(systemName: "chevron.left")
                        .foregroundStyle(TEXT)
                }
            }

            Spacer()

            Text("Stock Request")
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(TEXT)

            Spacer()

            Button {
                dismiss()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.white)
                        .frame(width: 40, height: 40)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BORDER, lineWidth: 1))
                    Image(systemName: "house")
                        .foregroundStyle(TEXT)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: - Meta Card

    private var metaCard: some View {
        let displayProject = !(meta.project_name ?? "").isEmpty ? meta.project_name! : projectName
        let displayProperty = !(meta.property_name ?? "").isEmpty ? meta.property_name! : propertyName
        let displayEngineer = !(meta.engineer_name ?? "").isEmpty ? meta.engineer_name! : engineerName
        let displayRequestId = !(meta.request_id ?? "").isEmpty ? meta.request_id! : requestId
        let displayMasterStatus = meta.master_status ?? "—"

        return VStack(spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Request #\(displayRequestId)")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(TEXT)
                        .lineLimit(1)

                    Text("\(displayProject) • \(displayProperty)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(MUTED)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Image(systemName: "person")
                            .font(.system(size: 12))
                            .foregroundStyle(MUTED)

                        Text(displayEngineer.isEmpty ? "—" : displayEngineer)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(red: 51/255, green: 65/255, blue: 85/255))

                        Text("•")
                            .foregroundStyle(Color(red: 148/255, green: 163/255, blue: 184/255))

                        Image(systemName: "calendar")
                            .font(.system(size: 12))
                            .foregroundStyle(MUTED)

                        Text(formatDateOnly(meta.deli_date ?? deliDate))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(red: 51/255, green: 65/255, blue: 85/255))
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    Circle()
                        .fill(getStatusAccent(displayMasterStatus))
                        .frame(width: 8, height: 8)

                    Text(displayMasterStatus.uppercased())
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(TEXT)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white)
                .overlay(
                    Capsule().stroke(getStatusAccent(displayMasterStatus), lineWidth: 1)
                )
                .clipShape(Capsule())
            }

            HStack(spacing: 0) {
                KpiItemView(label: "Requested", value: String(Int(meta.total_requested ?? 0)))
                divider
                KpiItemView(label: "Issued", value: String(Int(meta.total_issued ?? 0)))
                divider
                KpiItemView(label: "Returned", value: String(Int(meta.total_returned ?? 0)))
                divider
                KpiItemView(label: "Used", value: String(Int(meta.total_used ?? 0)))
                divider
                KpiItemView(label: "Remaining", value: String(Int(meta.total_remaining ?? 0)))
            }
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(red: 248/255, green: 250/255, blue: 253/255))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(red: 238/255, green: 242/255, blue: 247/255), lineWidth: 1)
            )

            HStack(spacing: 10) {
                metaChip(icon: "arrow.left.arrow.right", text: "\(Int(meta.transaction_count ?? 0)) transactions")
                metaChip(icon: "cube", text: "\(lines.count) items")
            }
        }
        .padding(14)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color(red: 231/255, green: 235/255, blue: 242/255), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, x: 0, y: 6)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private var divider: some View {
        Rectangle()
            .fill(BORDER)
            .frame(width: 1, height: 34)
    }

    @ViewBuilder
    private func metaChip(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(MUTED)

            Text(text)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(MUTED)
        }
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(.white)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(red: 238/255, green: 242/255, blue: 247/255), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if activeTab == .items {
                    if lines.isEmpty {
                        Text("No line items found for this request.")
                            .foregroundStyle(MUTED)
                            .padding(.top, 18)
                    } else {
                        ForEach(lines) { line in
                            lineCard(line)
                        }
                    }
                } else {
                    if transactions.isEmpty {
                        Text("No transactions found for this request.")
                            .foregroundStyle(MUTED)
                            .padding(.top, 18)
                    } else {
                        ForEach(transactions) { tx in
                            transactionCard(tx)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 22)
        }
        .refreshable {
            await load(true)
        }
    }

    // MARK: - Items Card

    @ViewBuilder
    private func lineCard(_ item: RequestLine) -> some View {
        let style = getStatusStyle(item.status)
        let accent = getStatusAccent(item.status)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(BRAND_BLUE.opacity(0.10))
                            .frame(width: 34, height: 34)

                        Image(systemName: "cube")
                            .foregroundStyle(BRAND_BLUE)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.item_name)
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(TEXT)
                            .lineLimit(2)

                        Text("Type: \(item.item_type) • WH \(item.warehouse)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(MUTED)
                    }
                }

                Spacer()

                Text(item.status.uppercased())
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(style.fg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(style.bg)
                    .overlay(
                        Capsule().stroke(Color.black.opacity(0.06), lineWidth: 1)
                    )
                    .clipShape(Capsule())
            }

            HStack(spacing: 8) {
                ChipView(icon: "number.circle", label: "Requested \(Int(item.requested_quantity))")

                if let issued = item.issued_quantity {
                    ChipView(icon: "arrow.up.circle", label: "Issued \(Int(issued))")
                }

                if let remaining = item.remaining_quantity {
                    ChipView(icon: "hourglass", label: "Remaining \(Int(remaining))")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Spacer()

                if (meta.master_status ?? "").lowercased() != "issued" {
                    Button {
                        activeLineItem = item
                        showScanner = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "qrcode.viewfinder")
                            Text("Scan QR")
                                .font(.system(size: 12, weight: .heavy))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(BRAND_BLUE)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
        .padding(14)
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(Color(red: 231/255, green: 235/255, blue: 242/255), lineWidth: 1)
                    )

                Rectangle()
                    .fill(accent)
                    .frame(width: 4)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }
        )
        .shadow(color: .black.opacity(0.06), radius: 14, x: 0, y: 6)
    }

    // MARK: - Transaction Card

    @ViewBuilder
    private func transactionCard(_ tx: TransactionRow) -> some View {
        let isOpen = expandedTxId == tx.transaction_request_id
        let style = getStatusStyle(tx.status)
        let accent = getStatusAccent(tx.status)
        let issuedLike = isIssuedLike(tx.status)

        let (_, _, remainingReturnable) = issuedLike
            ? computeReturnableForIssuedTx(issuedTxId: tx.transaction_request_id, logsByTx: logsByTx)
            : (0.0, 0.0, 0.0)

        let canReturn = issuedLike && remainingReturnable > 0

        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tx.transaction_request_id)
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(TEXT)
                            .lineLimit(1)

                        Text("Qty: \(Int(tx.transaction_quantity)) • \(tx.item_name) • WH \(tx.warehouse ?? "—")")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(MUTED)
                            .lineLimit(2)

                        if issuedLike {
                            Text("Returnable: \(Int(remainingReturnable))")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(MUTED)
                        }

                        if let issuedOn = tx.issued_on, !issuedOn.isEmpty {
                            Text("Issued On: \(formatDateTime(issuedOn))")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(MUTED)
                        }
                    }

                    Spacer()

                    Text(tx.status.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(style.fg)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(style.bg)
                        .clipShape(Capsule())

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            expandedTxId = isOpen ? nil : tx.transaction_request_id
                        }
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(accent)
                                .frame(width: 36, height: 36)

                            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                .foregroundStyle(.white)
                        }
                    }
                }

                if issuedLike {
                    HStack {
                        Spacer()

                        Button {
                            openReturnModal(tx)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.uturn.backward.circle")
                                Text(canReturn ? "Return" : "No Return Left")
                                    .font(.system(size: 12, weight: .heavy))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(canReturn ? BRAND_BLUE : Color(red: 148/255, green: 163/255, blue: 184/255))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(!canReturn)
                    }
                }
            }
            .padding(12)

            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Movement Logs")
                        .font(.headline)
                        .foregroundStyle(TEXT)

                    let txLogs = logsByTx[tx.transaction_request_id] ?? []
                    if txLogs.isEmpty {
                        Text("No logs found for this transaction.")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(MUTED)
                    } else {
                        ForEach(txLogs) { log in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("#\(log.log_id) • \(log.movement_type ?? "—")")
                                    .font(.caption.weight(.heavy))
                                    .foregroundStyle(TEXT)

                                Text("Batch: \(log.batch_id ?? "—") • Qty: \(Int(log.issued_quantity ?? 0))")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                                Text("To: \(log.issued_to_name ?? "—") • By: \(log.issued_by_name ?? "—")")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                                Text("Loc: \(log.location ?? "—") • WH: \(log.warehouse ?? "—")")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                                if let issuedOn = log.issued_on {
                                    Text("On: \(formatDateTime(issuedOn))")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))
                                }

                                if let ref = log.ref_request_id, !ref.isEmpty {
                                    Text("Ref: \(ref)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))
                                }
                            }
                            .padding(10)
                            .background(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(BORDER, lineWidth: 1)
                            )
                        }
                    }
                }
                .padding(12)
                .background(Color(red: 249/255, green: 250/255, blue: 251/255))
                .overlay(Divider(), alignment: .top)
            }
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color(red: 231/255, green: 235/255, blue: 242/255), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, x: 0, y: 6)
    }

    // MARK: - QR Error Dialog

    private var qrErrorDialog: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)

                    Text("Wrong QR Scanned")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(TEXT)

                    Spacer()

                    Button {
                        qrErrorVisible = false
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(red: 241/255, green: 245/255, blue: 249/255))
                                .frame(width: 34, height: 34)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(BORDER, lineWidth: 1)
                                )

                            Image(systemName: "xmark")
                                .foregroundStyle(TEXT)
                        }
                    }
                }

                ScrollView {
                    Text(qrErrorMessage)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))
                        .lineSpacing(3)
                }
                .frame(maxHeight: 260)

                HStack(spacing: 10) {
                    Button {
                        qrErrorVisible = false
                    } label: {
                        Text("Close")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(TEXT)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color(red: 241/255, green: 245/255, blue: 249/255))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        qrErrorVisible = false
                        showScanner = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "qrcode.viewfinder")
                            Text("Rescan QR")
                                .font(.subheadline.weight(.heavy))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(BRAND_BLUE)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: 420)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(BORDER, lineWidth: 1)
            )
            .padding(18)
        }
    }

    // MARK: - Return Dialog

    private var returnDialog: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .foregroundStyle(TEXT)

                    Text("Return Stock")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(TEXT)

                    Spacer()

                    Button {
                        closeReturnModal()
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(red: 241/255, green: 245/255, blue: 249/255))
                                .frame(width: 34, height: 34)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(BORDER, lineWidth: 1)
                                )

                            Image(systemName: "xmark")
                                .foregroundStyle(TEXT)
                        }
                    }
                }

                Text("Transaction: \(activeReturnTx?.transaction_request_id ?? "—")")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                Text("Item: \(activeReturnTx?.item_name ?? "—")")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                Text("Warehouse: \(activeReturnTx?.warehouse ?? "—")")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                Text("Max returnable: \(Int(activeReturnMax))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 55/255, green: 65/255, blue: 81/255))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Quantity to return")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(TEXT)

                    TextField("e.g. 2", text: $returnQtyInput)
                        .keyboardType(.decimalPad)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(BORDER, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .disabled(returnBusy)

                    Text("Must be ≤ \(Int(activeReturnMax)) and greater than 0")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(MUTED)
                }
                .padding(.top, 4)

                HStack(spacing: 10) {
                    Button {
                        closeReturnModal()
                    } label: {
                        Text("Cancel")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(TEXT)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color(red: 241/255, green: 245/255, blue: 249/255))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(returnBusy)

                    Button {
                        Task { await onConfirmReturn() }
                    } label: {
                        HStack(spacing: 8) {
                            if returnBusy {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "checkmark.circle")
                            }
                            Text(returnBusy ? "Returning…" : "Return")
                                .font(.subheadline.weight(.heavy))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(BRAND_BLUE)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(returnBusy)
                }
                .padding(.top, 6)
            }
            .padding(14)
            .frame(maxWidth: 420)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(BORDER, lineWidth: 1)
            )
            .padding(18)
        }
    }

    // MARK: - Load

    private func load(_ refresh: Bool) async {
        await MainActor.run {
            if !refresh {
                loading = true
            }
            errorMsg = nil
        }

        do {
            let payload = try await RequestDetailsAPI.fetch(requestId: requestId)

            await MainActor.run {
                meta = ApiHeader(
                    request_id: payload.header?.request_id ?? requestId,
                    parent_request_id: payload.header?.parent_request_id,
                    engineer_id: payload.header?.engineer_id,
                    engineer_name: payload.header?.engineer_name ?? engineerName,
                    project_name: payload.header?.project_name ?? projectName,
                    property_name: payload.header?.property_name ?? propertyName,
                    deli_date: payload.header?.deli_date ?? deliDate,
                    schedule_id: payload.header?.schedule_id,
                    phase_name: payload.header?.phase_name,
                    line_count: payload.header?.line_count,
                    transaction_count: payload.header?.transaction_count,
                    master_status: payload.header?.master_status,
                    total_requested: payload.header?.total_requested ?? 0,
                    total_issued: payload.header?.total_issued ?? 0,
                    total_remaining: payload.header?.total_remaining ?? 0,
                    total_returned: payload.header?.total_returned ?? 0,
                    total_used: payload.header?.total_used ?? 0
                )

                lines = payload.lines
                transactions = payload.transactions
                logsByTx = payload.logsByTransaction
                loading = false
            }
        } catch {
            await MainActor.run {
                loading = false
                errorMsg = error.localizedDescription
                lines = []
                transactions = []
                logsByTx = [:]
            }
        }
    }

    // MARK: - QR Scan Flow

    private func openQrErrorDialog(_ msg: String) {
        qrErrorMessage = msg
        qrErrorVisible = true
    }

    private func handleScanned(code: String) async {
        guard let activeLineItem else {
            await MainActor.run {
                openQrErrorDialog("No line item selected for scanning.")
            }
            return
        }

        guard let url = URL(string: code),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            await MainActor.run {
                openQrErrorDialog("Invalid QR Code: Not a valid URL.")
            }
            return
        }

        let parsedItem = components.queryItems?.first(where: { $0.name == "parsed_item_name" })?.value
        let parsedLocation = components.queryItems?.first(where: { $0.name == "parsed_location" })?.value
        let parsedWarehouse = components.queryItems?.first(where: { $0.name == "parsed_warehouse" })?.value

        guard let parsedItem, let parsedLocation, let parsedWarehouse else {
            await MainActor.run {
                openQrErrorDialog("Invalid QR Code: Missing required parameters.")
            }
            return
        }

        let expectedProjectCandidates = [
            meta.project_name,
            projectName
        ].compactMap { $0 }.filter { !$0.isEmpty }

        let expectedProjectOK = expectedProjectCandidates.contains {
            normStrict($0) == normStrict(parsedLocation)
        }

        let expectedWarehouseRaw = activeLineItem.warehouse
        let warehouseOK = normWarehouse(expectedWarehouseRaw) == normWarehouse(parsedWarehouse)

        let expectedItemRaw = activeLineItem.item_name
        let itemOK = normStrict(expectedItemRaw) == normStrict(parsedItem)

        guard expectedProjectOK && warehouseOK && itemOK else {
            let msg =
            """
            Wrong QR scanned.

            Selected request line is for:
            • Project: \(prettyLabel(meta.project_name ?? projectName))
            • Warehouse: \(prettyLabel(expectedWarehouseRaw))
            • Item: \(prettyLabel(expectedItemRaw))

            But this QR belongs to:
            • Project: \(prettyLabel(parsedLocation))
            • Warehouse: \(prettyLabel(parsedWarehouse))
            • Item: \(prettyLabel(parsedItem))

            Please scan the correct QR for the selected item.
            """

            await MainActor.run {
                openQrErrorDialog(msg)
            }
            return
        }

        do {
            let result = try await RequestDetailsAPI.lookup(
                parsedItem: parsedItem,
                loc: parsedLocation,
                wh: parsedWarehouse
            )

            let inv = result["inventory_details"] as? [String: Any]
            let backendParsedRaw = (inv?["parsed_item_name"] as? String) ?? (inv?["item_name"] as? String)
            let backendParsed = normStrict(backendParsedRaw)

            let requested = normStrict(activeLineItem.item_name)
            let scanned = normStrict(parsedItem)

            guard backendParsed == scanned, backendParsed == requested else {
                await MainActor.run {
                    openQrErrorDialog("Mismatch: scanned item does not match the selected line item.")
                }
                return
            }

            let params = InventoryScanRoute(
                parsed_item_name: parsedItem,
                parsed_location: parsedLocation,
                parsed_warehouse: parsedWarehouse,
                request_line_id: String(activeLineItem.request_line_id),
                item_name: activeLineItem.item_name,
                requested_quantity: String(Int(activeLineItem.requested_quantity)),
                item_type: activeLineItem.item_type,
                warehouse: activeLineItem.warehouse,
                location: activeLineItem.location ?? parsedLocation,
                request_id: meta.request_id ?? requestId,
                project_name: meta.project_name ?? projectName,
                property_name: meta.property_name ?? propertyName,
                engineer_id: meta.engineer_id ?? "",
                engineer_name: meta.engineer_name ?? engineerName,
                employee_code: employeeCode ?? "",
                deli_date: meta.deli_date ?? deliDate
            )

            await MainActor.run {
                scanRouteParams = params
                navigateToScan = true
            }
        } catch {
            await MainActor.run {
                openQrErrorDialog("Not Found: Item not found in backend.")
            }
        }
    }

    // MARK: - Return Flow

    private func openReturnModal(_ tx: TransactionRow) {
        let calc = computeReturnableForIssuedTx(issuedTxId: tx.transaction_request_id, logsByTx: logsByTx)
        activeReturnTx = tx
        activeReturnMax = calc.remainingReturnable
        returnQtyInput = calc.remainingReturnable > 0 ? String(Int(calc.remainingReturnable)) : ""
        returnModalVisible = true
    }

    private func closeReturnModal() {
        returnModalVisible = false
        returnQtyInput = ""
        returnBusy = false
        activeReturnTx = nil
        activeReturnMax = 0
    }

    private func onConfirmReturn() async {
        guard let activeReturnTx else { return }

        let qty = Double(returnQtyInput) ?? 0

        guard qty > 0 else {
            errorMsg = "Return quantity must be greater than 0."
            return
        }

        guard qty <= activeReturnMax + 0.0001 else {
            errorMsg = "Max returnable for this issued transaction is \(Int(activeReturnMax))."
            return
        }

        await MainActor.run {
            returnBusy = true
        }

        do {
            _ = try await RequestDetailsAPI.returnStock(
                issuedRequestId: activeReturnTx.transaction_request_id,
                engineerId: meta.engineer_id ?? "",
                performedBy: employeeCode ?? "Stock Manager",
                itemName: activeReturnTx.item_name,
                returnQuantity: qty,
                location: meta.project_name ?? projectName,
                warehouse: activeReturnTx.warehouse ?? "1",
                projectName: meta.project_name ?? projectName,
                propertyName: meta.property_name ?? propertyName
            )

            await MainActor.run {
                closeReturnModal()
            }

            await load(true)
        } catch {
            await MainActor.run {
                errorMsg = error.localizedDescription
                returnBusy = false
            }
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        StockRequestDetailsView(
            requestId: "REQ_20250923_135352",
            projectName: "Lakecitys",
            propertyName: "Luxury Villa",
            engineerName: "Jaswanth",
            deliDate: "2025-09-23T09:00:00",
            employeeCode: "EMP_CON_004"
        )
    }
}
