import SwiftUI
import Combine

// MARK: - Model

struct InventoryRow: Codable, Identifiable, Hashable {
    let id: String
    let raw: [String: AnyCodable]

    init(raw: [String: Any]) {
        let anyCodableMap = raw.mapValues { AnyCodable($0) }
        self.raw = anyCodableMap

        let generatedId =
            Self.pick(raw, keys: ["id", "item_id", "inventory_id", "sku"]).flatMap { "\($0)" }
            ?? UUID().uuidString

        self.id = generatedId
    }

    static func == (lhs: InventoryRow, rhs: InventoryRow) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func pick(_ row: [String: Any], keys: [String]) -> Any? {
        for key in keys {
            if let value = row[key],
               "\(value)".trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                return value
            }
        }
        return nil
    }
}

// MARK: - AnyCodable helper

struct AnyCodable: Codable, Hashable {
    let value: AnyHashable?

    init(_ value: Any?) {
        self.value = value as? AnyHashable
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let intVal = try? container.decode(Int.self) {
            value = intVal
        } else if let doubleVal = try? container.decode(Double.self) {
            value = doubleVal
        } else if let boolVal = try? container.decode(Bool.self) {
            value = boolVal
        } else if let stringVal = try? container.decode(String.self) {
            value = stringVal
        } else {
            value = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case let v as Int:
            try container.encode(v)
        case let v as Double:
            try container.encode(v)
        case let v as Bool:
            try container.encode(v)
        case let v as String:
            try container.encode(v)
        default:
            try container.encodeNil()
        }
    }
}

// MARK: - ViewModel

@MainActor
final class StockInventoryViewModel: ObservableObject {
    @Published var rows: [InventoryRow] = []
    @Published var loading: Bool = false
    @Published var paging: Bool = false
    @Published var query: String = ""

    private let baseURL = "https://test.datso.io"
    private let defaultLimit: Int
    private var offset: Int = 0
    private var hasMore: Bool = true
    private var isFetching: Bool = false

    init(limit: Int = 50) {
        self.defaultLimit = limit
    }

    var debouncedQuery: String {
        query
    }

    func onAppear() {
        if rows.isEmpty {
            Task { await fetchPage(reset: true) }
        }
    }

    func refresh() {
        Task { await fetchPage(reset: true) }
    }

    func loadMoreIfNeeded(currentItem: InventoryRow?) {
        guard let currentItem = currentItem else { return }
        guard let last = filteredRows.last else { return }

        if currentItem.id == last.id {
            Task { await fetchPage(reset: false) }
        }
    }

    var filteredRows: [InventoryRow] {
        let q = normalize(debouncedQuery)
        if q.isEmpty { return rows }

        return rows.filter { row in
            let raw = rawMap(from: row)

            let name = Self.pick(raw, keys: ["item_name", "name", "material_name", "master_item_name", "inventory_item_name"]) ?? ""
            let category = Self.pick(raw, keys: ["category", "item_category", "category_name", "type", "item_type"]) ?? ""
            let brand = Self.pick(raw, keys: ["brand", "brand_name", "make", "manufacturer"]) ?? ""
            let uom = Self.pick(raw, keys: ["uom", "unit", "uom_code"]) ?? ""
            let warehouse = Self.pick(raw, keys: ["warehouse", "warehouse_name", "location", "store", "store_name"]) ?? ""
            let sku = Self.pick(raw, keys: ["sku", "item_code", "code", "item_id"]) ?? ""

            let haystack = normalize([name, category, brand, uom, warehouse, sku].joined(separator: " "))
            return haystack.contains(q)
        }
    }

    var totalCount: Int {
        filteredRows.count
    }

    var lowCount: Int {
        filteredRows.reduce(into: 0) { partial, row in
            let raw = rawMap(from: row)
            let qty = Self.safeNum(Self.pick(raw, keys: [
                "available_qty", "available_quantity", "qty", "quantity", "stock", "available_stock"
            ]))

            if let qty, qty > 0, qty <= 5 {
                partial += 1
            }
        }
    }

    var zeroCount: Int {
        filteredRows.reduce(into: 0) { partial, row in
            let raw = rawMap(from: row)
            let qty = Self.safeNum(Self.pick(raw, keys: [
                "available_qty", "available_quantity", "qty", "quantity", "stock", "available_stock"
            ]))

            if qty == 0 {
                partial += 1
            }
        }
    }

    func fetchPage(reset: Bool) async {
        if isFetching { return }
        if !reset && !hasMore { return }

        isFetching = true
        defer {
            isFetching = false
            loading = false
            paging = false
        }

        if reset {
            loading = true
        } else {
            paging = true
        }

        let nextOffset = reset ? 0 : offset

        guard let url = URL(string: "\(baseURL)/all-inventory?limit=\(defaultLimit)&offset=\(nextOffset)") else {
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)

            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return
            }

            let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
            let list = extractList(from: jsonObject)

            if reset {
                rows = list
            } else {
                rows.append(contentsOf: list)
            }

            offset = nextOffset + list.count
            hasMore = list.count >= defaultLimit
        } catch {
            print("all-inventory fetch error:", error)
        }
    }

    private func extractList(from json: Any) -> [InventoryRow] {
        if let dict = json as? [String: Any] {
            if let inventory = dict["inventory"] as? [[String: Any]] {
                return inventory.map { InventoryRow(raw: $0) }
            }
            if let items = dict["items"] as? [[String: Any]] {
                return items.map { InventoryRow(raw: $0) }
            }
            if let data = dict["data"] as? [[String: Any]] {
                return data.map { InventoryRow(raw: $0) }
            }
        }

        if let array = json as? [[String: Any]] {
            return array.map { InventoryRow(raw: $0) }
        }

        return []
    }

    private func rawMap(from row: InventoryRow) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in row.raw {
            out[key] = value.value
        }
        return out
    }

    static func pick(_ row: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = row[key] {
                let text = "\(value)".trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    static func safeNum(_ value: String?, fallback: Double? = nil) -> Double? {
        guard let value else { return fallback }
        let n = Double(value)
        return n?.isFinite == true ? n : fallback
    }

    private func normalize(_ value: String) -> String {
        value
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - View

struct StockInventoryScreen: View {
    let embedded: Bool
    let limit: Int

    @StateObject private var vm: StockInventoryViewModel

    init(embedded: Bool = false, limit: Int = 50) {
        self.embedded = embedded
        self.limit = limit
        _vm = StateObject(wrappedValue: StockInventoryViewModel(limit: limit))
    }

    var body: some View {
        Group {
            if vm.loading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Loading inventory…")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10, pinnedViews: []) {
                        headerView

                        if vm.filteredRows.isEmpty {
                            Text("No inventory found")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
                                .padding(.top, 40)
                        } else {
                            ForEach(vm.filteredRows) { item in
                                InventoryCardView(item: item)
                                    .onAppear {
                                        vm.loadMoreIfNeeded(currentItem: item)
                                    }
                            }

                            if vm.paging {
                                ProgressView()
                                    .padding(.vertical, 16)
                            }
                        }
                    }
                    .padding(12)
                    .padding(.bottom, 18)
                }
            }
        }
        .onAppear {
            vm.onAppear()
        }
        .background(Color.clear)
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Stock Inventory")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))

                Spacer()
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))

                TextField("Search item / category / brand / location…", text: $vm.query)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if !vm.query.isEmpty {
                    Button {
                        vm.query = ""
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color(red: 243/255, green: 244/255, blue: 246/255))
                                .frame(width: 30, height: 30)

                            Image(systemName: "xmark")
                                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                                .font(.system(size: 12, weight: .bold))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 42)
            .padding(.horizontal, 12)
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.black.opacity(0.10), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(.bottom, 12)
    }
}

// MARK: - Inventory Card

struct InventoryCardView: View {
    let item: InventoryRow

    var body: some View {
        let raw = rawMap
        let name = pick(raw, keys: ["item_name", "name", "material_name", "master_item_name", "inventory_item_name"]) ?? "—"
        let category = pick(raw, keys: ["category", "item_category", "category_name", "type", "item_type"]) ?? ""
        let brand = pick(raw, keys: ["brand", "brand_name", "make", "manufacturer"]) ?? ""
        let uom = pick(raw, keys: ["uom", "unit", "uom_code"]) ?? ""

        let qtyText = pick(raw, keys: ["available_qty", "available_quantity", "qty", "quantity", "stock", "available_stock"])
        let qty = Double(qtyText ?? "")
        let warehouse = pick(raw, keys: ["warehouse", "warehouse_name", "location", "store", "store_name"]) ?? ""

        let updatedRaw = pick(raw, keys: ["updated_date", "updated_date_ist", "updated_at", "modified_at", "last_updated"])
        let updatedAt = formatPrettyDate(updatedRaw)

        let status: String = {
            if qty == nil { return "UNKNOWN" }
            if qty == 0 { return "OUT OF STOCK" }
            if let qty, qty <= 5 { return "LOW" }
            return "AVAILABLE"
        }()

        let chipColors: (bg: Color, border: Color) = {
            switch status {
            case "OUT OF STOCK":
                return (Color.red.opacity(0.14), Color.red.opacity(0.35))
            case "LOW":
                return (Color.orange.opacity(0.14), Color.orange.opacity(0.35))
            case "AVAILABLE":
                return (Color.green.opacity(0.14), Color.green.opacity(0.35))
            default:
                return (Color.gray.opacity(0.12), Color.gray.opacity(0.25))
            }
        }()

        let chipIcon: String = {
            switch status {
            case "OUT OF STOCK": return "exclamationmark.circle"
            case "LOW": return "exclamationmark.triangle"
            case "AVAILABLE": return "checkmark.circle"
            default: return "questionmark.circle"
            }
        }()

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(name)
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        if !category.isEmpty {
                            MetaPill(icon: "square.grid.2x2", text: category)
                        }

                        if !brand.isEmpty {
                            MetaPill(icon: "building.2", text: brand)
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Image(systemName: chipIcon)
                        .font(.system(size: 12, weight: .medium))
                    Text(status)
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(chipColors.bg)
                .overlay(
                    Capsule()
                        .stroke(chipColors.border, lineWidth: 1)
                )
                .clipShape(Capsule())
            }

            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)

            HStack(alignment: .top, spacing: 10) {
                KeyValueView(
                    keyText: "Available",
                    valueText: qtyText == nil ? "—" : "\(qtyText!) \(uom)"
                )

                KeyValueView(
                    keyText: "Location",
                    valueText: warehouse.isEmpty ? "—" : warehouse
                )

                KeyValueView(
                    keyText: "Updated",
                    valueText: updatedAt.isEmpty ? "—" : updatedAt
                )
            }
        }
        .padding(12)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 2)
    }

    private var rawMap: [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in item.raw {
            out[key] = value.value
        }
        return out
    }

    private func pick(_ row: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = row[key] {
                let text = "\(value)".trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    private func parseBackendDate(_ value: String?) -> Date? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        if let d = isoFrac.date(from: raw) ?? iso.date(from: raw) {
            return d
        }

        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd"
        ]

        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format

            if let d = formatter.date(from: raw) {
                return d
            }
        }

        return nil
    }

    private func formatPrettyDate(_ value: String?) -> String {
        guard let date = parseBackendDate(value) else { return "" }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone(identifier: "Asia/Kolkata")
        formatter.dateFormat = "d MMM yyyy"

        let base = formatter.string(from: date)
        let day = Calendar(identifier: .gregorian).component(.day, from: date)

        return base.replacingOccurrences(of: "\(day)", with: "\(day)\(ordinal(day))", options: .anchored)
    }

    private func ordinal(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "th" }
        switch n % 10 {
        case 1: return "st"
        case 2: return "nd"
        case 3: return "rd"
        default: return "th"
        }
    }
}

// MARK: - Small Components

struct MetaPill: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))

            Text(text)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color(red: 55/255, green: 65/255, blue: 81/255))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Color(red: 243/255, green: 244/255, blue: 246/255))
        .overlay(
            Capsule()
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
        .clipShape(Capsule())
    }
}

struct KeyValueView: View {
    let keyText: String
    let valueText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(keyText)
                .font(.system(size: 10, weight: .heavy))
                .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))

            Text(valueText)
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
