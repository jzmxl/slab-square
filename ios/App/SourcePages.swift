import Security
import SwiftUI

/// Publisher keys live in the iPhone's Keychain, never in the app's settings file.
enum Keys {
    private static func query(_ source: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "publisher-access", kSecAttrAccount: source]
    }
    static func read(_ source: String) -> String {
        var ask = query(source), found: CFTypeRef?
        ask[kSecReturnData] = true
        guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
    static func save(_ key: String, for source: String) {
        SecItemDelete(query(source) as CFDictionary)
        guard !key.isEmpty else { return }
        var item = query(source)
        item[kSecValueData] = Data(key.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

struct FullArticlesPage: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        Form {
            Section {
                ForEach(store.sourceNames, id: \.self) { name in
                    NavigationLink { SourceAccessPage(name: name) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                            Text(line(name)).font(.caption).foregroundColor(Theme.soft)
                        }
                    }
                }
            } footer: { Text("Stories open in full in the app when the source's feed carries the whole article.") }
        }
        .navigationTitle("Full articles").navigationBarTitleDisplayMode(.inline)
    }

    private func line(_ name: String) -> String {
        if store.choices.summaryOnly.contains(name) { return "Summaries only" }
        let count = store.fullCount(name)
        let how = store.choices.access[name] == nil ? "" : ", using publisher access"
        return count == 0 ? "No full articles received yet\(how)" : "\(count) full articles\(how)"
    }
}

struct SourceAccessPage: View {
    @EnvironmentObject private var store: Store
    let name: String
    @State private var address = ""
    @State private var header = "Authorization"
    @State private var key = ""
    @State private var message: String?
    @State private var worked = false
    @State private var checking = false

    var body: some View {
        Form {
            Section {
                Toggle("Show full articles in the app", isOn: Binding(
                    get: { !store.choices.summaryOnly.contains(name) },
                    set: { on in if on { store.choices.summaryOnly.remove(name) } else { store.choices.summaryOnly.insert(name) } }))
            }
            Section {
                TextField("Feed address", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Header name", text: $header).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Key, if they gave you one", text: $key)
                Button(checking ? "Checking" : "Check and save") {
                    guard !checking else { return }
                    checking = true
                    Task {
                        let result = await store.setAccess(Access(address: address.trimmingCharacters(in: .whitespacesAndNewlines),
                                                                  header: header.trimmingCharacters(in: .whitespacesAndNewlines)), key: key, for: name)
                        worked = result.ok; message = result.text; checking = false
                    }
                }
                if let message { Text(message).font(.footnote).foregroundColor(worked ? Theme.accent : .red) }
                if store.choices.access[name] != nil {
                    Button("Remove publisher access", role: .destructive) {
                        store.removeAccess(name); address = ""; key = ""; message = nil
                    }
                }
            } header: { Text("Publisher access") } footer: {
                Text("For a licensed feed the publisher has given you. It replaces this source's public news feed. The key is kept in this iPhone's Keychain.")
            }
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard address.isEmpty, let saved = store.choices.access[name] else { return }
            address = saved.address; header = saved.header; key = Keys.read(name)
        }
    }
}
