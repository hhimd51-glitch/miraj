import SwiftUI
import UIKit

struct SearchView: View {
    @ObservedObject var finder: Finder

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title.weight(.semibold))
                .foregroundColor(Palette.ink)

            if finder.denied {
                hint("Айфон программаға Wi-Fi желісін көруге рұқсат бермеген. Баптаулардан «Локальная сеть» дегенді қосыңыз.")
                action("Баптауларды ашу") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else if !finder.found.isEmpty {
                ForEach(finder.found) { box in
                    Button { finder.open(box) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(box.name).font(.headline).foregroundColor(Palette.ink)
                            Text(box.host).font(.subheadline).foregroundColor(Palette.soft)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Palette.key)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            } else if finder.searching {
                hint("Айфон мен Mi Box бір Wi-Fi-да болуы керек. Айфон рұқсат сұраса, «Разрешить» басыңыз.")
            } else {
                hint("Mi Box қосулы ма, айфонмен бір Wi-Fi-да ма, соны тексеріңіз. Mi Box-қа «Пульт» қосымшасы (pult.apk) орнатылып, бір рет ашылған болуы керек.")
            }

            if finder.searching {
                ProgressView().tint(Palette.lamp).scaleEffect(1.3).padding(.top, 8)
                    .accessibilityLabel("Ізделіп жатыр")
            } else {
                action("Қайта іздеу") { finder.search() }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 32)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: String {
        if finder.denied { return "Рұқсат керек" }
        if !finder.found.isEmpty { return "Mi Box таңдаңыз" }
        return finder.searching ? "Mi Box ізделіп жатыр" : "Mi Box табылмады"
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.body).foregroundColor(Palette.soft).fixedSize(horizontal: false, vertical: true)
    }

    private func action(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundColor(Palette.body)
                .background(Palette.lamp)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
}
