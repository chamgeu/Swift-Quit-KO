// Swift Quit KO — modified 2026-12-26. GPL-3.0.
import SwiftUI
import ServiceManagement
import ApplicationServices

final class Settings: ObservableObject {
    private static let key = "rules.v1"
    @Published var rules: Rules {
        didSet {
            guard oldValue != rules else { return }
            if let data = try? JSONEncoder().encode(rules) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
            restart()
        }
    }
    @Published var trusted = AXIsProcessTrusted()
    @Published var login = SMAppService.mainApp.status
    @Published var message = ""
    @Published var error: String?
    var changed: () -> Void = {}

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Rules.self, from: data), (1...15).contains(saved.delay) {
            rules = saved
        } else {
            rules = Rules()
        }
        Monitor.shared.report = { [weak self] in self?.message = $0 }
    }

    var state: String {
        if !rules.enabled { return "일시 정지됨" }
        if !trusted { return "손쉬운 사용 권한 필요" }
        if rules.selectedOnly && rules.included.isEmpty { return "자동 종료할 앱을 추가하세요" }
        return "창 닫기 감지 중"
    }

    func restart() {
        message = ""
        Monitor.shared.configure(rules, trusted: trusted)
        changed()
    }

    func refresh() {
        let access = AXIsProcessTrusted()
        if access != trusted {
            trusted = access
            restart()
        }
        if login != SMAppService.mainApp.status { login = SMAppService.mainApp.status }
    }

    func authorize() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func toggleLogin(_ value: Bool) {
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = "로그인 항목을 변경할 수 없습니다. 응용 프로그램 폴더에서 실행 중인지 확인하세요.\n\(error.localizedDescription)"
        }
        refresh()
    }

    func add() {
        let panel = NSOpenPanel()
        panel.title = "앱 선택"
        panel.prompt = "추가"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var items = rules.list
        var skipped: [String] = []
        for url in panel.urls {
            let name = FileManager.default.displayName(atPath: url.path)
            guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty,
                  !Rules.protectedIDs.contains(id.lowercased()) else {
                skipped.append(name)
                continue
            }
            if !items.contains(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
                items.append(Target(id: id, name: name))
            }
        }
        rules.list = items
        if !skipped.isEmpty {
            error = "항상 보호되는 앱이거나 앱 식별자를 확인할 수 없습니다.\n" + skipped.joined(separator: ", ")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: Settings
    @State private var confirmAll = false
    @State private var showError = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "xmark.rectangle")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text("마지막 창 닫기").font(.title2.bold())
                    Text(model.state).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("자동 종료", isOn: $model.rules.enabled).toggleStyle(.switch)
            }.padding(.horizontal, 24).padding(.top, 20)
            Form {
                if !model.trusted {
                    Section {
                        HStack {
                            Label("창을 감지하려면 손쉬운 사용에서 Swift Quit KO를 켜세요.", systemImage: "hand.raised")
                            Spacer()
                            Button("권한 설정") { model.authorize() }.buttonStyle(.borderedProminent)
                        }
                    }
                }
                Section {
                    Picker("자동 종료 대상", selection: Binding(get: { model.rules.selectedOnly }, set: {
                        if $0 { model.rules.selectedOnly = true } else { confirmAll = true }
                    })) {
                        Text("목록에 있는 앱만").tag(true)
                        Text("목록에 있는 앱 제외").tag(false)
                    }.pickerStyle(.menu)
                    Stepper("마지막 창을 닫고 \(model.rules.delay)초 후 종료", value: $model.rules.delay, in: 1...15)
                }
                Section {
                    if model.rules.list.isEmpty {
                        Text(model.rules.selectedOnly ? "아래에서 앱을 추가하면 자동 종료가 시작됩니다." : "제외한 앱이 없습니다.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.rules.list) { item in
                        HStack(spacing: 10) {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.id) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 26, height: 26)
                            } else {
                                Image(systemName: "app").frame(width: 26)
                            }
                            Text(item.name).lineLimit(1)
                            Spacer()
                            Button { model.rules.list.removeAll { $0.id == item.id } } label: {
                                Image(systemName: "minus.circle")
                            }.buttonStyle(.borderless).help("목록에서 제거")
                        }.help(item.id)
                    }
                    Button { model.add() } label: { Label("앱 추가…", systemImage: "plus") }
                        .buttonStyle(.borderless)
                } header: {
                    Text(model.rules.selectedOnly ? "자동 종료할 앱" : "계속 실행할 앱")
                } footer: {
                    Text("Finder와 uBar는 항상 보호됩니다. 창을 최소화하거나 앱을 숨기면 계속 실행됩니다.")
                }
                Section {
                    Toggle("로그인 시 자동 실행", isOn: Binding(
                        get: { model.login == .enabled || model.login == .requiresApproval },
                        set: { model.toggleLogin($0) }
                    )).toggleStyle(.switch)
                    if model.login == .requiresApproval {
                        Button("시스템 설정에서 로그인 항목 허용…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary) }
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                Text("Swift Quit KO  2.0").foregroundStyle(.secondary)
                Spacer()
                Button("Swift Quit KO 종료") { NSApp.terminate(nil) }
            }.padding(.horizontal, 22).padding(.vertical, 12)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 490, idealHeight: 640)
        .alert("목록 밖의 앱도 종료할까요?", isPresented: $confirmAll) {
            Button("취소", role: .cancel) {}
            Button("제외 목록 사용") { model.rules.selectedOnly = false }
        } message: { Text("계속 실행할 앱 목록에 없는 일반 앱은 마지막 창을 닫으면 종료됩니다. 메신저와 다운로드 앱을 확인하세요.") }
        .onChange(of: model.error) { _, value in showError = value != nil }
        .alert("설정 확인", isPresented: $showError) {
            Button("확인") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
}
