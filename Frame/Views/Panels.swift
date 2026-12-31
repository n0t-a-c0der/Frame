import SwiftUI

/// Choose who picks the frame, then the frame itself.
struct FramesPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(PickMode.allCases) { mode in
                    Chip(title: mode.rawValue, selected: model.pick == mode) { model.setPick(mode) }
                }
                Spacer(minLength: 0)
                flipButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Mirror frame", horizontal: true)
                flipButton("arrow.up.and.down.righttriangle.up.righttriangle.down", "Turn frame upside down", horizontal: false)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.composition.name).font(.headline)
                Text(line).font(.footnote).foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2, reservesSpace: true)
            }

            if model.pick == .scene {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SceneKind.allCases) { s in
                            Chip(title: s.name, symbol: s.symbol, selected: model.scene == s) { model.choose(scene: s) }
                        }
                    }
                }
            }
            strip
        }
    }

    private var line: String {
        guard model.pick == .auto else { return model.composition.howTo }
        guard let advice = model.advice else { return "Point the camera at your scene." }
        return "\(advice.scene.name) found. \(model.composition.howTo)"
    }

    private var options: [FrameID] {
        model.pick == .scene ? model.scene.frames : Composition.all.map(\.id)
    }

    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(options) { id in FrameTile(id: id, selected: id == model.frame) {
                        model.choose(frame: id, keepScene: model.pick == .scene)
                    } }
                }
            }
            .onAppear { reader.scrollTo(model.frame, anchor: .center) }
            .onChange(of: model.frame) { _, new in withAnimation { reader.scrollTo(new, anchor: .center) } }
        }
    }

    private func flipButton(_ symbol: String, _ label: String, horizontal: Bool) -> some View {
        Button { model.toggleFlip(horizontal: horizontal) } label: {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 36, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct FrameTile: View {
    let id: FrameID
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FrameLines(frame: id, width: 1)
                .padding(5)
                .frame(width: 78, height: 52)
                .background(.white.opacity(selected ? 0.22 : 0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white, lineWidth: selected ? 2 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityLabel(Composition.of(id).name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// ND, graduated ND and exposure. All of it can be changed during a take.
struct LightPanel: View {
    @EnvironmentObject private var camera: CameraEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(NDFilter.label(stops: camera.ndStops)).font(.title3.weight(.bold).monospacedDigit())
                Spacer()
                Text("\(shutterText(camera.liveShutter))  ISO \(Int(camera.liveISO.rounded()))")
                    .font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
            }
            NDDial(stops: Binding(get: { camera.ndStops }, set: { camera.setND($0) }))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ExposureMode.allCases.filter { $0 != .film || camera.mode == .video }) { m in
                        Chip(title: m.rawValue, selected: camera.exposureMode == m) { camera.setExposureMode(m) }
                    }
                    Divider().frame(height: 22)
                    Text("Sky").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    ForEach(GradFilter.allCases) { g in
                        Chip(title: g.rawValue, selected: camera.grad == g) { camera.setGrad(g) }
                    }
                }
            }
            detail
        }
    }

    @ViewBuilder private var detail: some View {
        switch camera.exposureMode {
        case .auto:
            note("Brightness follows the scene. ND darkens it by the stops you set.")
        case .film:
            HStack {
                note(filmNote)
                Spacer(minLength: 8)
                Chip(title: "Meter again", selected: false) { camera.meterAgain() }
            }
        case .manual:
            VStack(spacing: 4) {
                LogSlider(label: "Shutter", text: shutterText(camera.manualShutter), value: camera.manualShutter,
                          range: camera.limits.minShutter...camera.limits.maxShutter) { camera.setManual(shutter: $0) }
                LogSlider(label: "ISO", text: "\(Int(camera.manualISO.rounded()))", value: camera.manualISO,
                          range: camera.limits.minISO...camera.limits.maxISO) { camera.setManual(iso: $0) }
                if camera.missingStops > 0.1 { note("The camera is at its darkest setting.") }
            }
        }
    }

    private var filmNote: String {
        if camera.glassStops > 0.5 {
            return "Bright scene. For film-look motion blur, add a glass ND\(1 << Int(camera.glassStops.rounded(.up)))."
        }
        return "Shutter held at film speed for natural motion blur."
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
    }

    private func shutterText(_ s: Double) -> String { "1/\(Int((1 / max(s, 0.00001)).rounded()))" }
}

/// A variable ND ring, laid flat. Drag anywhere along it, or tap a mark.
struct NDDial: View {
    @Binding var stops: Double

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 18
            let span = max(geo.size.width - inset * 2, 1)
            ZStack(alignment: .topLeading) {
                // The strip gets darker as the filter does.
                Capsule()
                    .fill(LinearGradient(colors: [.white, Color(white: 0.04)], startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .frame(height: 28)
                Circle().fill(.black).overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 34, height: 34)
                    .position(x: inset + span * CGFloat(stops / 6), y: 14)
                ForEach(NDFilter.allCases) { nd in
                    Text(nd == .clear ? "0" : "\(1 << nd.rawValue)")
                        .font(.caption.weight(abs(stops - nd.stops) < 0.05 ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(.white.opacity(abs(stops - nd.stops) < 0.05 ? 1 : 0.65))
                        .position(x: inset + span * CGFloat(nd.stops / 6), y: 44)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let raw = Double(min(max((drag.location.x - inset) / span, 0), 1)) * 6
                // Settle on whole filters when close, move freely between them.
                stops = abs(raw - raw.rounded()) < 0.14 ? raw.rounded() : (raw * 10).rounded() / 10
            })
        }
        .frame(height: 54)
        .sensoryFeedback(.selection, trigger: Int(stops * 2))
        .accessibilityElement()
        .accessibilityLabel("ND filter")
        .accessibilityValue(NDFilter.label(stops: stops))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: stops = min(6, stops.rounded() + 1)
            case .decrement: stops = max(0, stops.rounded() - 1)
            @unknown default: break
            }
        }
    }
}

/// Shutter and ISO double at each step, so the slider works in stops too.
struct LogSlider: View {
    let label: String
    let text: String
    let value: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.footnote).frame(width: 50, alignment: .leading)
            Slider(value: Binding(get: { log2(min(max(value, range.lowerBound), range.upperBound)) }, set: { set(pow(2, $0)) }),
                   in: log2(range.lowerBound)...log2(range.upperBound))
                .accessibilityLabel(label)
                .accessibilityValue(text)
            Text(text).font(.footnote.monospacedDigit()).frame(width: 52, alignment: .trailing)
        }
    }
}
