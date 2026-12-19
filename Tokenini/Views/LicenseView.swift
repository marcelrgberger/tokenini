import SwiftUI

struct LicenseView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 16) {
            Text("Open Source Licenses").font(.title2.bold())
            Picker("License", selection: $selection) {
                Text(verbatim: "Tokenini · MIT").tag(0)
                Text(verbatim: "Sparkle 2.9.0").tag(1)
                Text(verbatim: "Octicons · MIT").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                if let url = Bundle.main.url(forResource: ["LICENSE", "Sparkle", "Octicons"][selection], withExtension: selection == 0 ? nil : "txt"),
                   let text = try? String(contentsOf: url, encoding: .utf8) {
                    Text(verbatim: text).font(.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                } else { Link("GitHub", destination: repository) }
            }.id(selection)
            HStack {
                Link("GitHub", destination: repository)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 610, height: 510)
    }
    private var repository: URL {
        URL(string: ["https://github.com/marcelrgberger/tokenini",
                     "https://github.com/sparkle-project/Sparkle/tree/2.9.0",
                     "https://github.com/primer/octicons"][selection])!
    }
}
