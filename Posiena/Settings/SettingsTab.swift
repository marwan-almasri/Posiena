import SwiftUI

struct SettingsTab: View {
    @AppStorage(DetectorKey.pose) private var poseEnabled = true
    @AppStorage(DetectorKey.face) private var faceEnabled = true
    @AppStorage(DetectorKey.hand) private var handEnabled = true
    @AppStorage(DetectorKey.scene) private var sceneEnabled = true
    @AppStorage(DetectorKey.maxPeople) private var maxPeople: Int = DetectorKey.maxPeopleDefault
    @AppStorage(PoseModelVariant.storageKey) private var modelVariant: PoseModelVariant = .full

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Pose skeleton", isOn: $poseEnabled)
                    Toggle("Face landmarks", isOn: $faceEnabled)
                    Toggle("Hand landmarks", isOn: $handEnabled)
                    Toggle("Scene", isOn: $sceneEnabled)
                } header: {
                    Text("Detectors")
                } footer: {
                    Text("Each detector runs independently and overlays on the camera. Disable any you don't need to save battery.")
                }

                Section {
                    Stepper(
                        "People: \(maxPeople)",
                        value: $maxPeople,
                        in: DetectorKey.maxPeopleRange
                    )
                } header: {
                    Text("Detector capacity")
                } footer: {
                    Text("Maximum people tracked simultaneously. Applies to pose, face, and hands (hands tracks up to 2× this number).")
                }

                Section {
                    Picker("Variant", selection: $modelVariant) {
                        ForEach(PoseModelVariant.allCases) { variant in
                            Text(variant.displayName).tag(variant)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!poseEnabled)
                } header: {
                    Text("Pose model")
                } footer: {
                    Text(footerText(for: modelVariant))
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func footerText(for variant: PoseModelVariant) -> String {
        switch variant {
        case .full: return "Balanced accuracy and speed."
        case .heavy: return "Highest accuracy, slower per frame."
        }
    }
}
