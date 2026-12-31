import SwiftUI

/// Every frame with its picture and best use.
struct LibraryView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    ForEach(FrameFamily.allCases) { family in
                        VStack(alignment: .leading, spacing: 14) {
                            Text(family.rawValue).font(.title2.bold())
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 14, alignment: .top)], spacing: 20) {
                                ForEach(Composition.all.filter { $0.family == family }) { c in
                                    NavigationLink(value: c.id) { card(c) }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Compositions")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: FrameID.self) { id in
                CompositionDetail(composition: .of(id)) { dismiss() }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func card(_ c: Composition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SamplePicture(frame: c.id, lineWidth: 1)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(c.name).font(.subheadline.weight(.semibold))
            Text(c.bestFor).font(.caption).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.leading)
        }
        .contentShape(Rectangle())
    }
}

struct CompositionDetail: View {
    @EnvironmentObject private var model: AppModel
    let composition: Composition
    let onUse: () -> Void
    @State private var showLines = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SamplePicture(frame: composition.id, showLines: showLines, lineWidth: 2)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                Toggle("Show frame on picture", isOn: $showLines)
                Text(composition.effect).font(.title3.weight(.medium))
                part("Best for", composition.bestFor)
                part("Line it up", composition.howTo)
                part("Suggested in", SceneKind.scenes(using: composition.id).map(\.name).joined(separator: ", "))
                part("Picture", SamplePicture.caption(composition.id))
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(composition.name)
        .safeAreaInset(edge: .bottom) {
            Button {
                model.choose(frame: composition.id)
                onUse()
            } label: {
                Text("Use this frame").font(.headline).foregroundStyle(.black)
                    .frame(maxWidth: 460, minHeight: 52).background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            Text(text)
        }
    }
}
