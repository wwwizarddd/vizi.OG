import SwiftUI

struct AboutButton: View {
    @State private var open = false
    var body: some View {
        Button("About & privacy") { open = true }
            .foregroundStyle(Color.dim).frame(maxWidth: .infinity, minHeight: 44)
            .sheet(isPresented: $open) { About() }
    }
}

private struct About: View {
    @Environment(\.dismiss) private var dismiss
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack { Brand(); Spacer(); Text(version).foregroundStyle(Color.dim) }
                    Text("An independent remote for the VIZIO SB3851-D0. This project is unaffiliated with VIZIO.")
                    heading("How your data is used")
                    Text("vizi.OG uses the local network to find and control your soundbar. There’s no vizi.OG account, advertising or analytics. The developer doesn’t receive your settings, listening activity or pairing details.")
                    Text("The app sends your home Wi-Fi name and password directly to the paired bar only when you confirm setup. It doesn’t save the password. Pair on a network you trust and only confirm the bar in front of you.")
                    Text("Pairing details and unfinished setup are stored in this iPhone’s Keychain. Use Forget soundbar or discard an unfinished setup in Connection to remove them. Forgetting doesn’t remove your home network from the bar.")
                    Text("Personal presets are saved in the app on this iPhone and can be included in device backups. Delete individual presets from the library. Preview changes never go to the bar, but presets you save in preview stay in your library.")
                    heading("Community")
                    Text("Thanks to exiva, raman325, the pyvizio contributors and ConnorTroy for sharing their SmartCast research.")
                    NavigationLink("Third-party notices") { Notices() }
                        .frame(minHeight: 44)
                    Text("For help, use GitHub Issues in wwwizarddd/vizi.OG. Leave out passwords, addresses, serial numbers and pairing tokens.")
                        .font(.callout).foregroundStyle(Color.dim)
                }.padding(22).lineSpacing(3)
            }.background(Color.canvas)
                .navigationTitle("About & privacy").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
    private func heading(_ name: String) -> some View {
        Text(name).font(.title3.bold()).padding(.top, 6).accessibilityAddTraits(.isHeader)
    }
}

private struct Notices: View {
    private let entries: [String] = {
        guard let url = Bundle.main.url(forResource: "Notices", withExtension: "txt"),
              let contents = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return contents.components(separatedBy: "\n\n──────────\n\n")
    }()
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(entries.indices, id: \.self) { index in
                    Text(verbatim: entries[index]).font(.footnote).textSelection(.enabled)
                    Divider()
                }
            }.padding()
        }.navigationTitle("Third-party notices").navigationBarTitleDisplayMode(.inline)
    }
}
