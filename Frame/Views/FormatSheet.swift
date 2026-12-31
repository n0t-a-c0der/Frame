import SwiftUI

/// Resolution, frame rate, shape and quality. Lists only what this iPhone's camera offers.
struct FormatSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var camera: CameraEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Resolution", selection: change(\.size)) {
                        ForEach(camera.sizes, id: \.self) { Text($0.name).tag($0) }
                    }
                    Picker("Frames per second", selection: change(\.fps)) {
                        ForEach(camera.rates, id: \.self) { Text("\($0)").tag($0) }
                    }
                } footer: { Text("24 looks like film. 60 and above can be slowed down when you edit.") }

                Section {
                    Picker("Shape", selection: change(\.aspect)) {
                        ForEach(AspectOption.allCases) { Text("\($0.name)  \($0.use)").tag($0) }
                    }
                    LabeledContent("Video size", value: "\(Int(camera.pictureSize.width)) × \(Int(camera.pictureSize.height))")
                } footer: { if let tip { Text(tip) } }

                Section("Quality") {
                    Picker("Format", selection: change(\.codec)) {
                        ForEach(VideoCodec.allCases) { Text("\($0.name)  \($0.use)").tag($0) }
                    }
                    LabeledContent("One minute uses about", value: "\(megabytes) MB")
                    Toggle("Stabilisation", isOn: change(\.steady))
                    Toggle("Record sound", isOn: change(\.sound))
                    Toggle("Black and white video", isOn: change(\.mono))
                }

                Section("On screen") {
                    Toggle("Alignment guide", isOn: $model.guideOn)
                    Toggle("Level line", isOn: $model.levelOn)
                    VStack(alignment: .leading) {
                        Text("Frame brightness")
                        Slider(value: $model.lineOpacity, in: 0.2...1).accessibilityLabel("Frame brightness")
                    }
                }
            }
            .navigationTitle("Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func change<T>(_ key: WritableKeyPath<RecordingSettings, T>) -> Binding<T> {
        Binding(get: { camera.settings[keyPath: key] }, set: { new in
            var s = camera.settings
            s[keyPath: key] = new
            camera.apply(s)
        })
    }

    private var megabytes: Int {
        let bits = camera.settings.codec.bitRate(width: Int(camera.pictureSize.width), height: Int(camera.pictureSize.height),
                                                 fps: Double(camera.settings.fps))
        return bits * 60 / 8 / 1_000_000
    }

    /// Cropping a wide video out of an upright phone throws most of the picture away.
    private var tip: String? {
        guard let ratio = camera.settings.aspect.ratio, ratio != 1 else { return nil }
        let upright = camera.isUpright
        if ratio > 1, upright { return "Turn the phone sideways to record this shape at full resolution." }
        if ratio < 1, !upright { return "Hold the phone upright to record this shape at full resolution." }
        return nil
    }
}
