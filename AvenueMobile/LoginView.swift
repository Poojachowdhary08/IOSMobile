import SwiftUI
import Combine

// MARK: - Constants
private let LOGIN_API_BASE = "https://test.datso.io"

// MARK: - Helpers
@MainActor
final class LoginViewModel: ObservableObject {
    @Published var phoneNumber: String = ""      // E.164, e.g. +911234567890
    @Published var verificationCode: String = ""
    @Published var otpSent: Bool = false
    @Published var showPasswordLogin: Bool = false
    @Published var showPassword: Bool = false
    @Published var password: String = ""
    @Published var errorPhone: String = ""
    @Published var errorOTP: String = ""
    @Published var isBusy: Bool = false

    // Persisted session
    @AppStorage("login_type") var loginType: String = ""
    @AppStorage("phone_number") var storedPhone: String = ""
    @AppStorage("refresh_token") var refreshToken: String = ""
    @AppStorage("device_id") var deviceId: String = ""

    func ensureDeviceId() {
        if deviceId.isEmpty { deviceId = UUID().uuidString }
    }

    private func validInternationalPhone(_ raw: String) -> Bool {
        let digits = raw.filter(\.isNumber)
        return raw.first == "+" && digits.count >= 10
    }

    func sendOTP() async {
        errorPhone = ""; errorOTP = ""
        isBusy = true; defer { isBusy = false }

        guard validInternationalPhone(phoneNumber) else {
            errorPhone = "Please enter a valid phone number including country code (e.g., +91...)."
            return
        }
        ensureDeviceId()

        let url = URL(string: "\(LOGIN_API_BASE)/send-otp/")!
        let payload: [String: String] = [
            "phone_number": phoneNumber,
            "device_id": deviceId
        ]

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.addValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if (200..<300).contains(http.statusCode) {
                otpSent = true
            } else {
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
                throw NSError(domain: "OTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg ?? "Failed to send OTP."])
            }
        } catch {
            errorPhone = error.localizedDescription
        }
    }

    func verifyOTP() async {
        errorOTP = ""
        isBusy = true; defer { isBusy = false }

        guard validInternationalPhone(phoneNumber) else {
            errorPhone = "Please enter a valid phone number."
            return
        }
        ensureDeviceId()

        let url = URL(string: "\(LOGIN_API_BASE)/verify-otp/")!
        let payload: [String: String] = [
            "phone_number": phoneNumber,
            "otp": verificationCode,
            "device_id": deviceId
        ]

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.addValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if (200..<300).contains(http.statusCode),
               let refresh = json?["refresh_token"] as? String {
                // ✅ Write session keys. App root will flip view automatically.
                storedPhone = phoneNumber
                refreshToken = refresh
                loginType = "phone"
            } else {
                let msg = json?["detail"] as? String ?? "Invalid OTP."
                throw NSError(domain: "OTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
            }
        } catch {
            errorOTP = error.localizedDescription
        }
    }

    func loginWithPassword() async {
        errorPhone = ""
        isBusy = true; defer { isBusy = false }

        guard validInternationalPhone(phoneNumber) else {
            errorPhone = "Please enter a valid phone number."
            return
        }
        guard !password.isEmpty else {
            errorOTP = "Password cannot be empty."
            return
        }
        ensureDeviceId()

        let url = URL(string: "\(LOGIN_API_BASE)/login-password")!
        let payload: [String: String] = [
            "phone_number": phoneNumber,
            "password": password,
            "device_id": deviceId
        ]

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.addValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if (200..<300).contains(http.statusCode),
               let refresh = json?["refresh_token"] as? String {
                // ✅ Write session keys. App root will flip view automatically.
                storedPhone = phoneNumber
                refreshToken = refresh
                loginType = "password"
            } else {
                let msg = json?["detail"] as? String ?? "Login failed."
                throw NSError(domain: "LOGIN", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
            }
        } catch {
            errorOTP = error.localizedDescription
        }
    }

    func forgotPassword() async {
        errorOTP = ""
        isBusy = true; defer { isBusy = false }

        guard validInternationalPhone(phoneNumber) else {
            errorPhone = "Enter a valid phone number first."
            return
        }

        let url = URL(string: "\(LOGIN_API_BASE)/forgot-password")!
        let payload: [String: String] = [ "phone_number": phoneNumber ]

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.addValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if !(200..<300).contains(http.statusCode) {
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
                throw NSError(domain: "FORGOT", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg ?? "Password reset failed."])
            }
        } catch {
            errorOTP = error.localizedDescription
        }
    }
}

// MARK: - View
struct LoginPage: View {
    @StateObject private var vm = LoginViewModel()

    // Local UI state for +91 number
    @State private var localIndianNumber = "" // digits only; UI renders +91 prefix

    var body: some View {
        NavigationStack {
            ZStack {
                gradientBG
                ScrollView {
                    VStack(spacing: 20) {
                        headerLogo

                        VStack(spacing: 16) {
                            Text("Welcome")
                                .font(.system(size: 24, weight: .bold))
                            Text("Sign in to continue to Avenue Realty")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        formCard
                        footerLinks
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 24)
                }
            }
            .navigationTitle("")
            #if os(iOS)
            .navigationBarHidden(true)
            #endif
        }
        .onAppear {
            vm.ensureDeviceId()
            composePhone()
        }
        .onChange(of: localIndianNumber) { _ in composePhone() }
    }

    // MARK: - UI Sections

    private var gradientBG: some View {
        LinearGradient(
            colors: [
                Color(.sRGB, red: 0.95, green: 0.97, blue: 1.0, opacity: 1.0),
                Color(.sRGB, red: 0.98, green: 0.99, blue: 1.0, opacity: 1.0)
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var headerLogo: some View {
        AsyncImage(url: URL(string: "https://avenuerealty.in/wp-content/uploads/2022/12/cropped-Avenue-reality-logo.png")) { phase in
            switch phase {
            case .success(let img):
                img.resizable().scaledToFit().frame(height: 100).padding(.top, 24)
            case .failure(_):
                Text("Avenue Realty").font(.title).foregroundStyle(.blue.opacity(0.8)).padding(.top, 24)
            case .empty:
                ProgressView().frame(width: 100, height: 100).padding(.top, 24)
            @unknown default:
                EmptyView()
            }
        }
    }

    private var formCard: some View {
        VStack(spacing: 16) {
            if vm.showPasswordLogin {
                phoneInput
                if !vm.errorPhone.isEmpty { errorText(vm.errorPhone) }
                passwordField
                Button {
                    Task { await vm.loginWithPassword() }
                } label: { primaryButtonLabel("Login") }
                .disabled(vm.isBusy)
                .padding(.top, 6)

                HStack {
                    Button("Forgot Password?") { Task { await vm.forgotPassword() } }
                        .font(.footnote)
                    Spacer()
                    Button("Login with OTP") {
                        vm.showPasswordLogin = false
                        vm.otpSent = false
                        vm.verificationCode = ""
                    }
                    .font(.footnote)
                }
                .foregroundStyle(.blue)
                .padding(.top, 4)

            } else {
                phoneInput
                if !vm.errorPhone.isEmpty { errorText(vm.errorPhone) }

                if !vm.otpSent {
                    Button {
                        Task { await vm.sendOTP() }
                    } label: { primaryButtonLabel("Send OTP") }
                    .disabled(vm.isBusy)
                    .padding(.top, 6)
                } else {
                    otpField
                    if !vm.errorOTP.isEmpty { errorText(vm.errorOTP) }
                    Button {
                        Task { await vm.verifyOTP() }
                    } label: { primaryButtonLabel("Verify OTP") }
                    .disabled(vm.isBusy)
                    .padding(.top, 6)
                }

                Button("Login with Password") {
                    vm.showPasswordLogin = true
                    vm.otpSent = false
                    vm.verificationCode = ""
                }
                .font(.footnote)
                .foregroundStyle(.blue)
                .padding(.top, 2)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white)
                .shadow(color: .black.opacity(0.08), radius: 12, x: 0, y: 6)
        )
        .padding(.top, 8)
    }

    private var footerLinks: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation {
                    vm.showPasswordLogin = false
                    vm.otpSent = false
                    vm.verificationCode = ""
                }
            } label: { Text("Use OTP") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)

            Text("•").foregroundStyle(.secondary)

            Button {
                withAnimation {
                    vm.showPasswordLogin = true
                    vm.otpSent = false
                    vm.verificationCode = ""
                }
            } label: { Text("Use Password") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .padding(.top, 4)
    }

    // MARK: - Fields

    private var phoneInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Phone Number").font(.caption.bold()).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                Text("+91")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(Color.gray.opacity(0.12))
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))

                TextField("Enter 10-digit number", text: Binding(
                    get: { localIndianNumber },
                    set: { newVal in
                        let filtered = newVal.filter(\.isNumber)
                        if filtered.count <= 10 { localIndianNumber = filtered }
                    })
                )
                #if os(iOS)
                .keyboardType(.numberPad)
                .textInputAutocapitalization(.never)
                #endif
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Color.gray.opacity(0.06))
                .clipShape(.rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
            }
        }
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Password").font(.caption.bold()).foregroundStyle(.secondary)
            HStack {
                if vm.showPassword {
                    TextField("Enter Password", text: $vm.password)
                        .textContentType(.password)
                        #if os(iOS)
                        .disableAutocorrection(true)
                        .autocapitalization(.none)
                        #endif
                } else {
                    SecureField("Enter Password", text: $vm.password)
                        .textContentType(.password)
                        #if os(iOS)
                        .disableAutocorrection(true)
                        .autocapitalization(.none)
                        #endif
                }
                Button { vm.showPassword.toggle() } label: {
                    Image(systemName: vm.showPassword ? "eye.slash" : "eye").foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Color.gray.opacity(0.06))
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
        }
    }

    private var otpField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("OTP").font(.caption.bold()).foregroundStyle(.secondary)
            TextField("Enter OTP", text: $vm.verificationCode)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Color.gray.opacity(0.06))
                .clipShape(.rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
        }
    }

    // MARK: - Helpers

    private func primaryButtonLabel(_ title: String) -> some View {
        Text(title)
            .foregroundColor(.white)
            .fontWeight(.bold)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                LinearGradient(colors: [Color.blue, Color.blue.opacity(0.8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)
    }

    private func errorText(_ text: String) -> some View {
        Text(text)
            .foregroundColor(.red)
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func composePhone() {
        let digits = localIndianNumber.filter(\.isNumber)
        vm.phoneNumber = digits.isEmpty ? "+91" : "+91" + digits
    }
}

// MARK: - Previews
#Preview("LoginPage") {
    NavigationStack { LoginPage() }
}
