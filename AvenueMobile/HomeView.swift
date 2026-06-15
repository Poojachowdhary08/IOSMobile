import SwiftUI
import UserNotifications
import Combine
import Network

#if os(iOS)
import UIKit
#endif

// MARK: - Models

struct Employee: Codable {
    let first_name: String?
    let last_name: String?
    let email: String?
    let phone_number: String?
    let job_title: String?
    let employee_code: String?
}

struct HomeSummary: Codable {
    let pendingTasks: Int?
    let pending_tasks: Int?
    let pendingCount: Int?
    let pending_count: Int?
    let totalPendingTasks: Int?
    let total_pending_tasks: Int?
    let pending_task_count: Int?
    let pending_task_for_today: Int?
}

struct CachedEmployee: Codable {
    let employee: Employee
}

struct CachedSummary: Codable {
    let data: HomeSummary
    let lastSyncedAt: TimeInterval
}

struct CachedRequestedCount: Codable {
    let total: Int
    let lastSyncedAt: TimeInterval
}

enum HomePanel: String {
    case properties
    case tasks
    case avenueAsk
    case stockRequests
    case stockRequested
    case stockInventory
}

struct MetricCardModel: Identifiable {
    let id = UUID()
    let key: String
    let title: String
    let value: Int
    let systemIcon: String
    let iconBg: Color
    let loading: Bool
    let onTap: () -> Void
}

// MARK: - ViewModel

@MainActor
final class HomeViewModel: ObservableObject {
    // Session / App
    @AppStorage("login_type") var loginType: String = ""
    @AppStorage("phone_number") var phoneNumber: String = ""
    @AppStorage("refresh_token") var refreshToken: String = ""
    @AppStorage("device_id") var deviceId: String = ""
    @AppStorage("font_scale") var fontScale: Double = 1.0

    // API
    private let base = "https://prod.datso.io"

    // Network
    private var monitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "HomeNetworkMonitor")

    // Published UI state
    @Published var employee: Employee?
    @Published var online: Bool = true
    @Published var activePanel: HomePanel = .properties

    @Published var profileVisible: Bool = false
    @Published var logoutConfirmVisible: Bool = false
    @Published var logoutBusy: Bool = false

    @Published var requestedTotalCount: Int = 0
    @Published var requestedCountLoading: Bool = false

    @Published var homeSummary: HomeSummary?
    @Published var summaryLoading: Bool = false

    @Published var totalProperties: Int = 0
    @Published var isLoadingEmployee: Bool = true

    // Refresh keys
    @Published var propertiesRefreshKey: Int = 0
    @Published var tasksRefreshKey: Int = 0

    // Versioning
    var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "unknown"
    }

    private let appStoreURL = URL(string: "https://play.google.com/apps/internaltest/4700915658512810305")!

    // MARK: - Lifecycle

    func onAppear() {
        startNetworkMonitoring()
        registerForNotificationResponse()

        Task {
            await fetchEmployee()
            await fetchHomeSummary()
            await fetchRequestedTotalCount()
            applyDefaultPanelForRole()
        }
    }

    deinit {
        monitor?.cancel()
    }

    // MARK: - Helpers

    private func employeeCacheKey() -> String {
        "cached_employee"
    }

    private func summaryCacheKey() -> String {
        "home_summary:\(employee?.employee_code ?? "unknown")"
    }

    private func requestedCountCacheKey() -> String {
        "stock_requests_total:\(employee?.employee_code ?? "unknown")"
    }

    var fullName: String {
        let fn = employee?.first_name ?? ""
        let ln = employee?.last_name ?? ""
        let combined = "\(fn) \(ln)".trimmingCharacters(in: .whitespacesAndNewlines)
        return combined.isEmpty ? "—" : combined
    }

    var normalizedRole: String {
        let raw = (employee?.job_title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if raw.contains("stock manager") || raw == "stock_manager" {
            return "stock_manager"
        }
        if raw.contains("site engineer") || raw == "site_engineer" {
            return "site_engineer"
        }
        if raw.contains("avenue backend engineer") || raw.contains("backend engineer") || raw == "avenue_backend_engineer" {
            return "avenue_backend_engineer"
        }
        return "default"
    }

    var isStockManager: Bool {
        normalizedRole == "stock_manager"
    }

    var pendingTasksCount: Int {
        homeSummary?.pendingTasks ??
        homeSummary?.pending_tasks ??
        homeSummary?.pendingCount ??
        homeSummary?.pending_count ??
        homeSummary?.totalPendingTasks ??
        homeSummary?.total_pending_tasks ??
        homeSummary?.pending_task_count ??
        homeSummary?.pending_task_for_today ??
        0
    }

    var isFullScreen: Bool {
        isStockManager ||
        activePanel == .stockRequests ||
        activePanel == .stockRequested ||
        activePanel == .stockInventory
    }

    func applyDefaultPanelForRole() {
        if isStockManager {
            activePanel = .stockInventory
        }
    }

    // MARK: - Network Monitoring

    private func startNetworkMonitoring() {
        guard monitor == nil else { return }

        let monitor = NWPathMonitor()
        self.monitor = monitor

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            Task { @MainActor in
                let connected = (path.status == .satisfied)
                self.online = connected

                if connected {
                    await self.fetchEmployee()
                    await self.fetchHomeSummary()
                    await self.fetchRequestedTotalCount()
                } else {
                    self.loadEmployeeFromCacheIfNeeded()
                    self.loadSummaryFromCacheIfNeeded()
                    self.loadRequestedCountFromCacheIfNeeded()
                }
            }
        }

        monitor.start(queue: monitorQueue)
    }

    // MARK: - Employee

    func fetchEmployee() async {
        if loginType.isEmpty {
            isLoadingEmployee = false
            return
        }

        if loginType == "email" {
            let admin = Employee(
                first_name: "Admin",
                last_name: "Datso",
                email: "datso.admin@gmail.com",
                phone_number: "9876543210",
                job_title: "Admin",
                employee_code: "EMP_CON_999"
            )
            employee = admin
            saveEmployeeToCache(admin)
            isLoadingEmployee = false
            return
        }

        if !online {
            loadEmployeeFromCacheIfNeeded()
            isLoadingEmployee = false
            return
        }

        guard !phoneNumber.isEmpty,
              let url = URL(string: "\(base)/employees/\(phoneNumber)") else {
            isLoadingEmployee = false
            return
        }

        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(Employee.self, from: data)
            employee = decoded
            saveEmployeeToCache(decoded)
        } catch {
            loadEmployeeFromCacheIfNeeded()
        }

        isLoadingEmployee = false
    }

    private func saveEmployeeToCache(_ employee: Employee) {
        if let data = try? JSONEncoder().encode(employee) {
            UserDefaults.standard.set(data, forKey: employeeCacheKey())
        }
    }

    private func loadEmployeeFromCacheIfNeeded() {
        if let cacheData = UserDefaults.standard.data(forKey: employeeCacheKey()),
           let cachedEmployee = try? JSONDecoder().decode(Employee.self, from: cacheData) {
            self.employee = cachedEmployee
        }
    }

    // MARK: - Home Summary

    func fetchHomeSummary() async {
        guard let emp = employee?.employee_code, !emp.isEmpty else { return }

        if !online {
            loadSummaryFromCacheIfNeeded()
            return
        }

        summaryLoading = true
        defer { summaryLoading = false }

        guard let url = URL(string: "\(base)/employees/\(emp)/home-summary") else { return }

        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(HomeSummary.self, from: data)
            homeSummary = decoded
            saveSummaryToCache(decoded)
        } catch {
            loadSummaryFromCacheIfNeeded()
        }
    }

    private func saveSummaryToCache(_ summary: HomeSummary) {
        let payload = CachedSummary(data: summary, lastSyncedAt: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: summaryCacheKey())
        }
    }

    private func loadSummaryFromCacheIfNeeded() {
        if let data = UserDefaults.standard.data(forKey: summaryCacheKey()),
           let decoded = try? JSONDecoder().decode(CachedSummary.self, from: data) {
            self.homeSummary = decoded.data
        }
    }

    // MARK: - Requested Count

    func fetchRequestedTotalCount() async {
        guard let _ = employee?.employee_code else { return }

        if !online {
            loadRequestedCountFromCacheIfNeeded()
            return
        }

        requestedCountLoading = true
        defer { requestedCountLoading = false }

        var components = URLComponents(string: "\(base)/all-requests")
        components?.queryItems = [
            URLQueryItem(name: "limit", value: "1"),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "parent_only", value: "true"),
            URLQueryItem(name: "status", value: "REQUESTED")
        ]

        guard let url = components?.url else { return }

        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let total = Int(obj?["total"] as? NSNumber ?? 0)
            requestedTotalCount = total
            saveRequestedCountToCache(total)
        } catch {
            loadRequestedCountFromCacheIfNeeded()
        }
    }

    private func saveRequestedCountToCache(_ total: Int) {
        let payload = CachedRequestedCount(total: total, lastSyncedAt: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: requestedCountCacheKey())
        }
    }

    private func loadRequestedCountFromCacheIfNeeded() {
        if let data = UserDefaults.standard.data(forKey: requestedCountCacheKey()),
           let decoded = try? JSONDecoder().decode(CachedRequestedCount.self, from: data) {
            requestedTotalCount = decoded.total
        }
    }

    // MARK: - Navigation actions

    func showPropertiesInline() {
        activePanel = .properties
        propertiesRefreshKey += 1
    }

    func showTasksInline() {
        activePanel = .tasks
        tasksRefreshKey += 1
    }

    // MARK: - Metric cards

    var metricCards: [MetricCardModel] {
        let requestsCard = MetricCardModel(
            key: "requests",
            title: "Requests",
            value: requestedTotalCount,
            systemIcon: "doc.text",
            iconBg: Color(red: 233/255, green: 230/255, blue: 1.0),
            loading: requestedCountLoading,
            onTap: { [weak self] in self?.activePanel = .stockRequests }
        )

        let propertiesCard = MetricCardModel(
            key: "total_properties",
            title: "Total Properties",
            value: totalProperties,
            systemIcon: "house",
            iconBg: Color(red: 233/255, green: 230/255, blue: 1.0),
            loading: false,
            onTap: { [weak self] in self?.showPropertiesInline() }
        )

        let pendingTasksCard = MetricCardModel(
            key: "pending_tasks",
            title: "Pending Tasks",
            value: pendingTasksCount,
            systemIcon: "checkmark.circle",
            iconBg: Color(red: 233/255, green: 230/255, blue: 1.0),
            loading: summaryLoading,
            onTap: { [weak self] in self?.showTasksInline() }
        )

        let requestedCard = MetricCardModel(
            key: "requested",
            title: "Requested",
            value: requestedTotalCount,
            systemIcon: "tray.full",
            iconBg: Color(red: 233/255, green: 230/255, blue: 1.0),
            loading: requestedCountLoading,
            onTap: { [weak self] in self?.activePanel = .stockRequested }
        )

        if normalizedRole == "stock_manager" {
            return [requestsCard]
        }

        if normalizedRole == "avenue_backend_engineer" {
            return [propertiesCard, pendingTasksCard, requestedCard]
        }

        return [propertiesCard, pendingTasksCard]
    }

    // MARK: - Logout

    func requestLogout() {
        profileVisible = false
        logoutConfirmVisible = true
    }

    func doLogout() async {
        logoutBusy = true
        defer { logoutBusy = false }

        logoutConfirmVisible = false
        profileVisible = false

        clearSession()
    }

    private func clearSession() {
        loginType = ""
        phoneNumber = ""
        refreshToken = ""
        deviceId = ""
    }

    // MARK: - Store

    func openStore() {
        #if os(iOS)
        UIApplication.shared.open(appStoreURL)
        #endif
    }

    // MARK: - Notifications

    private func registerForNotificationResponse() {
        NotificationCenter.default.addObserver(
            forName: Notification.Name("DeepLinkOpen"),
            object: nil,
            queue: .main
        ) { note in
            if let urlString = note.userInfo?["url"] as? String,
               let url = URL(string: urlString) {
                #if os(iOS)
                UIApplication.shared.open(url)
                #endif
            }
        }
    }
}

// MARK: - View

struct HomeScreen: View {
    @StateObject private var vm = HomeViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                VStack(spacing: 0) {
                    if vm.activePanel != .avenueAsk {
                        headerBar
                    }

                    if vm.isLoadingEmployee && vm.employee == nil {
                        loadingView
                    } else {
                        mainContent
                    }

                    bottomNav
                }

                if vm.profileVisible {
                    profileOverlay
                }

                if vm.logoutConfirmVisible {
                    logoutConfirmOverlay
                }
            }
            .background(Color(red: 246/255, green: 247/255, blue: 251/255).ignoresSafeArea())
            .onAppear {
                vm.onAppear()
            }
            .navigationBarBackButtonHidden(true)
        }
    }

    // MARK: - Header
    // Tapping the Avenue logo now opens the profile sheet

    private var headerBar: some View {
        HStack {
            Button {
                vm.profileVisible = true
            } label: {
                AsyncImage(url: URL(string: "https://avenuerealty.in/wp-content/uploads/2022/12/cropped-Avenue-reality-logo.png")) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(width: 68, height: 40)
                    case .failure(_):
                        Text("Avenue")
                            .font(.headline)
                    case .empty:
                        ProgressView()
                            .frame(width: 68, height: 40)
                    @unknown default:
                        EmptyView()
                    }
                }
                .frame(width: 74, alignment: .leading)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("Dashboard")
                .font(.system(size: 15 * vm.fontScale, weight: .bold))
                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))

            Spacer()

            Image(systemName: vm.online ? "wifi" : "wifi.slash")
                .foregroundColor(vm.online ? .green : .red)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .background(Color.white)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)
        }
    }

    // MARK: - Loading

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .scaleEffect(1.2)
            Text("Loading dashboard…")
                .font(.system(size: 14 * vm.fontScale, weight: .semibold))
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Main Content
    @ViewBuilder
    private var mainContent: some View {
        if vm.activePanel == .avenueAsk {
            AvenueAskPlaceholderView(
                employeeName: vm.employee?.first_name ?? "—",
                online: vm.online,
                onBack: {
                    vm.activePanel = vm.isStockManager ? .stockInventory : .properties
                }
            )
        } else if vm.isFullScreen {
            VStack(spacing: 10) {
                metricsGrid
                    .padding(.horizontal, 14)
                    .padding(.top, 12)

                Group {
                    switch vm.activePanel {
                    case .stockInventory:
                        StockInventoryScreen(embedded: false, limit: 50)

                    case .stockRequests:
                        StockManagerView(
                            employeeCode: vm.employee?.employee_code ?? "",
                            parentStatus: nil
                        )

                    case .stockRequested:
                        StockManagerView(
                            employeeCode: vm.employee?.employee_code ?? "",
                            parentStatus: "REQUESTED"
                        )

                    default:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 14)
            }
        } else {
            ScrollView {
                VStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.black.opacity(0.03))
                        .frame(height: 8)
                        .padding(.top, 8)

                    metricsGrid

                    Group {
                        if vm.activePanel == .properties {
                            PropertiesEmbeddedView(
                                employee: vm.employee,
                                online: vm.online,
                                refreshKey: vm.propertiesRefreshKey,
                                onCountChange: { count in
                                    vm.totalProperties = count
                                }
                            )
                        } else {
                            TaskListEmbeddedView(
                                employee: EmbeddedEmployeeSwift(
                                    first_name: vm.employee?.first_name,
                                    last_name: vm.employee?.last_name,
                                    employee_code: vm.employee?.employee_code,
                                    email: vm.employee?.email,
                                    job_title: vm.employee?.job_title,
                                    phone_number: vm.employee?.phone_number
                                ),
                                active: true,
                                online: vm.online,
                                refreshKey: vm.tasksRefreshKey,
                                onTasksChanged: {
                                    Task {
                                        vm.tasksRefreshKey += 1
                                        await vm.fetchHomeSummary()
                                    }
                                }
                            )
                        }
                    }

                    Spacer(minLength: 80)
                }
                .padding(.horizontal, 14)
            }
        }
    }

    // MARK: - Metrics Grid

    private var metricsGrid: some View {
        let cards = vm.metricCards

        return Group {
            if cards.count == 3 {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12)
                    ],
                    spacing: 12
                ) {
                    ForEach(cards) { card in
                        MetricCardView(card: card, fontScale: vm.fontScale)
                    }
                }
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12)
                    ],
                    spacing: 12
                ) {
                    ForEach(cards) { card in
                        MetricCardView(card: card, fontScale: vm.fontScale)
                    }
                }
            }
        }
    }

    // MARK: - Bottom Nav
    // "User" button removed from all roles; replaced with "Mic" button.
    // Profile is now accessible via the Avenue logo in the header.

    private var bottomNav: some View {
        HStack {
            if vm.normalizedRole == "stock_manager" {
                BottomNavButton(
                    icon: "shippingbox",
                    label: "Stock",
                    active: vm.activePanel == .stockInventory,
                    fontScale: vm.fontScale
                ) {
                    vm.activePanel = .stockInventory
                }

                BottomNavButton(
                    icon: "doc.text",
                    label: "Requests",
                    active: vm.activePanel == .stockRequests || vm.activePanel == .stockRequested,
                    fontScale: vm.fontScale
                ) {
                    vm.activePanel = .stockRequests
                }

                // Mic button (replaces User)
                BottomNavButton(
                    icon: "mic",
                    label: "Mic",
                    active: false,
                    fontScale: vm.fontScale
                ) {
                    // Handle mic action here
                }
            } else if vm.normalizedRole == "avenue_backend_engineer" {
                BottomNavButton(
                    icon: "house",
                    label: "Properties",
                    active: vm.activePanel == .properties,
                    fontScale: vm.fontScale
                ) {
                    vm.showPropertiesInline()
                }

                BottomNavButton(
                    icon: "checkmark.circle",
                    label: "Tasks",
                    active: vm.activePanel == .tasks,
                    fontScale: vm.fontScale
                ) {
                    vm.showTasksInline()
                }

                BottomNavButton(
                    icon: "shippingbox",
                    label: "Stock",
                    active: vm.activePanel == .stockInventory,
                    fontScale: vm.fontScale
                ) {
                    vm.activePanel = .stockInventory
                }

                BottomNavButton(
                    icon: "tray.full",
                    label: "Requested",
                    active: vm.activePanel == .stockRequested,
                    fontScale: vm.fontScale
                ) {
                    vm.activePanel = .stockRequested
                }

                // Mic button (replaces User)
                BottomNavButton(
                    icon: "mic",
                    label: "Mic",
                    active: false,
                    fontScale: vm.fontScale
                ) {
                    // Handle mic action here
                }
            } else {
                BottomNavButton(
                    icon: "house",
                    label: "Properties",
                    active: vm.activePanel == .properties,
                    fontScale: vm.fontScale
                ) {
                    vm.showPropertiesInline()
                }

                BottomNavButton(
                    icon: "sparkles",
                    label: "Avenue Ask",
                    active: vm.activePanel == .avenueAsk,
                    fontScale: vm.fontScale
                ) {
                    vm.activePanel = .avenueAsk
                }

                BottomNavButton(
                    icon: "checkmark.circle",
                    label: "Tasks",
                    active: vm.activePanel == .tasks,
                    fontScale: vm.fontScale
                ) {
                    vm.showTasksInline()
                }

                // Mic button (replaces User)
                BottomNavButton(
                    icon: "mic",
                    label: "Mic",
                    active: false,
                    fontScale: vm.fontScale
                ) {
                    // Handle mic action here
                }
            }
        }
        .frame(height: 62)
        .frame(maxWidth: .infinity)
        .background(Color.white)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)
        }
    }

    // MARK: - Profile Overlay
    // Now triggered by tapping the Avenue logo in the header

    private var profileOverlay: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture {
                    vm.profileVisible = false
                }

            VStack(alignment: .leading, spacing: 10) {
                ProfileRow(icon: "person", value: vm.fullName, fontScale: vm.fontScale)
                ProfileRow(icon: "envelope", value: vm.employee?.email ?? "—", fontScale: vm.fontScale)
                ProfileRow(icon: "phone", value: vm.employee?.phone_number ?? "—", fontScale: vm.fontScale)
                ProfileRow(icon: "briefcase", value: vm.employee?.job_title ?? "—", fontScale: vm.fontScale)
                ProfileRow(icon: "person.text.rectangle", value: vm.employee?.employee_code ?? "—", fontScale: vm.fontScale)

                Divider()
                    .background(Color.blue.opacity(0.18))

                Text("Text Size")
                    .font(.system(size: 11 * vm.fontScale, weight: .bold))
                    .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))

                VStack(spacing: 4) {
                    HStack(spacing: 10) {
                        Text("A")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundColor(.gray)

                        Slider(value: $vm.fontScale, in: 0.85...1.4, step: 0.05)

                        Text("A")
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundColor(.black)
                    }

                    Text("\(Int(vm.fontScale * 100))%")
                        .font(.system(size: 10 * vm.fontScale, weight: .semibold))
                        .foregroundColor(.gray)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("App Version: \(vm.currentAppVersion)")
                        .font(.system(size: 10 * vm.fontScale, weight: .semibold))
                        .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                }

                HStack {
                    Spacer()
                    Button {
                        vm.requestLogout()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("Logout")
                                .font(.system(size: 10 * vm.fontScale, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .frame(width: 100, height: 34)
                        .background(Color.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(width: 300)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.blue.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.15), radius: 18, x: 0, y: 8)
            .padding(.top, 70)   // anchors just below the header bar
            .padding(.leading, 14)
        }
    }

    // MARK: - Logout Confirm

    private var logoutConfirmOverlay: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture {
                    if !vm.logoutBusy {
                        vm.logoutConfirmVisible = false
                    }
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.12))
                            .frame(width: 32, height: 32)

                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .foregroundColor(.blue)
                    }

                    Text("Logout")
                        .font(.system(size: 14 * vm.fontScale, weight: .bold))
                        .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                }

                Text("Are you sure you want to logout?")
                    .font(.system(size: 12 * vm.fontScale, weight: .semibold))
                    .foregroundColor(Color(red: 55/255, green: 65/255, blue: 81/255))

                HStack {
                    Spacer()

                    Button {
                        vm.logoutConfirmVisible = false
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 12 * vm.fontScale, weight: .bold))
                            .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.black.opacity(0.12), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(vm.logoutBusy)

                    Button {
                        Task {
                            await vm.doLogout()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if vm.logoutBusy {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .foregroundColor(.white)
                                Text("Logout")
                                    .font(.system(size: 12 * vm.fontScale, weight: .bold))
                                    .foregroundColor(.white)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.red)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(vm.logoutBusy)
                }
            }
            .padding(14)
            .frame(width: 340)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(16)
        }
    }
}

// MARK: - Reusable Views

struct MetricCardView: View {
    let card: MetricCardModel
    let fontScale: Double

    var body: some View {
        Button(action: card.onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.title)
                        .font(.system(size: 10 * fontScale, weight: .medium))
                        .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))

                    Text(card.loading ? "…" : "\(card.value)")
                        .font(.system(size: 20 * fontScale, weight: .bold))
                        .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))

                    Spacer(minLength: 22)
                }

                Spacer()

                ZStack {
                    Circle()
                        .fill(card.iconBg)
                        .frame(width: 32, height: 32)

                    Image(systemName: card.systemIcon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Color(red: 107/255, green: 114/255, blue: 128/255))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 90)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }
}

struct BottomNavButton: View {
    let icon: String
    let label: String
    let active: Bool
    let fontScale: Double
    let action: () -> Void

    var body: some View {
        let color = active ? Color.blue : Color.gray

        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(color)

                Text(label)
                    .font(.system(size: 11 * fontScale, weight: .bold))
                    .foregroundColor(color)
                    .lineLimit(1)
            }
            .frame(width: 66)
        }
        .buttonStyle(.plain)
    }
}

struct ProfileRow: View {
    let icon: String
    let value: String
    let fontScale: Double

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.blue.opacity(0.10))
                    .frame(width: 24, height: 24)

                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundColor(Color(red: 11/255, green: 61/255, blue: 145/255))
            }

            Text(value)
                .font(.system(size: 12 * fontScale, weight: .medium))
                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

struct AvenueAskPlaceholderView: View {
    let employeeName: String
    let online: Bool
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button(action: onBack) {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("Back")
                    }
                }
                Spacer()
            }

            Text("Avenue Ask")
                .font(.title2.bold())

            Text("Hello, \(employeeName)")
                .font(.headline)

            Text(online ? "Online" : "Offline")
                .foregroundStyle(online ? .green : .red)

            Text("Replace this with your actual SwiftUI Avenue Ask screen.")
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 246/255, green: 247/255, blue: 251/255))
    }
}

// MARK: - Preview

#Preview {
    UserDefaults.standard.setValue("email", forKey: "login_type")
    return HomeScreen()
}
