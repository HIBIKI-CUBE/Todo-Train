//
//  FontLicensesView.swift
//  Todo train
//
//  同梱した点の字体の表示。DotGothic16 は SIL Open Font License 1.1。
//

import SwiftUI

struct FontLicensesView: View {
    struct Entry: Identifiable {
        var id: String { resource }
        var name: String
        var note: String
        var resource: String
    }

    static let entries = [
        Entry(
            name: "DotGothic16",
            note: "掲示板の字に使っています。SIL Open Font License 1.1 のフォントです。",
            resource: "DotGothic16-OFL"
        ),
        Entry(
            name: "JF Dot jiskan16s（漢字の一部）",
            note: "DotGothic16 に無い漢字に使っています。全角の部分はパブリックドメインです。",
            resource: "JFDotJiskan16sKanji-LICENSE"
        ),
    ]

    var body: some View {
        List {
            ForEach(Self.entries) { entry in
                Section {
                    Text(entry.note)
                        .font(.footnote)
                    Text(Self.text(resource: entry.resource))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Text(entry.name)
                }
            }
        }
        .navigationTitle("フォント")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func text(resource: String, bundle: Bundle = .main) -> String {
        guard let url = bundle.url(forResource: resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return ""
        }
        return text
    }
}
