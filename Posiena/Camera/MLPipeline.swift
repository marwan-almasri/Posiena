import Combine
import Foundation
import SwiftUI
import UIKit
import MediaPipeTasksVision

// MARK: - PoseModelVariant

enum PoseModelVariant: String, CaseIterable, Identifiable {
    case full
    case heavy

    static let storageKey = "poseModelVariant"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .full: return "Full"
        case .heavy: return "Heavy"
        }
    }

    var bundleResourceName: String {
        switch self {
        case .full: return "pose_landmarker_full"
        case .heavy: return "pose_landmarker_heavy"
        }
    }
}

// MARK: - DetectorKey

// UserDefaults keys for the per-detector enable toggles and the shared people-count limit.
enum DetectorKey {
    static let pose = "detector.pose.enabled"
    static let face = "detector.face.enabled"
    static let hand = "detector.hand.enabled"
    static let scene = "detector.scene.enabled"
    static let maxPeople = "detector.maxPeople"

    static let maxPeopleDefault = 3
    static let maxPeopleRange: ClosedRange<Int> = 1...5
}

// MARK: - MLPipeline

final class MLPipeline: ObservableObject {
    @Published var overlayShapes: [OverlayShape] = []
    @Published var latestResult: String?
    @Published var isCapturing = false
    @Published var showError = false
    @Published var errorMessage: String?

    private var poseTask: PoseLandmarker?
    private var faceTask: FaceLandmarker?
    private var handTask: HandLandmarker?
    private var sceneTask: ImageClassifier?
    private var loadedPoseVariant: PoseModelVariant?
    private var loadedPoseCount: Int?
    private var loadedFaceCount: Int?
    private var loadedHandCount: Int?

    private let poseDelegate = PoseDelegate()
    private let faceDelegate = FaceDelegate()
    private let handDelegate = HandDelegate()
    private let sceneDelegate = SceneDelegate()

    private var poseShapes: [OverlayShape] = []
    private var faceShapes: [OverlayShape] = []
    private var handShapes: [OverlayShape] = []

    private var poseCount = 0
    private var faceCount = 0
    private var handCount = 0
    private var sceneLabel: String?

    private var frameCount = 0
    private static let landmarkFrameStride = 3   // pose/face/hand: every 3rd frame (~10fps)
    private static let sceneFrameStride = 30     // scene: every 30th frame (~1fps)

    private static let posePalette: [Color] = [.green, .cyan, .yellow, .mint, .teal]
    private static let handPalette: [Color] = [
        .orange, .blue, .purple, .red, .indigo,
        .yellow, .green, .cyan, .gray, .brown,
    ]
    private static let faceColor: Color = .pink
    private static let minVisibility: Float = 0.5

    init() {
        poseDelegate.pipeline = self
        faceDelegate.pipeline = self
        handDelegate.pipeline = self
        sceneDelegate.pipeline = self
        applyDefaults()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(defaultsChanged),
            name: UserDefaults.didChangeNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Defaults sync

    @objc private func defaultsChanged() {
        DispatchQueue.main.async { [weak self] in self?.applyDefaults() }
    }

    private func applyDefaults() {
        let d = UserDefaults.standard
        let poseOn = (d.object(forKey: DetectorKey.pose) as? Bool) ?? true
        let faceOn = (d.object(forKey: DetectorKey.face) as? Bool) ?? true
        let handOn = (d.object(forKey: DetectorKey.hand) as? Bool) ?? true
        let sceneOn = (d.object(forKey: DetectorKey.scene) as? Bool) ?? true
        let variant = d.string(forKey: PoseModelVariant.storageKey)
            .flatMap(PoseModelVariant.init(rawValue:)) ?? .full
        let rawPeople = (d.object(forKey: DetectorKey.maxPeople) as? Int) ?? DetectorKey.maxPeopleDefault
        let people = min(max(rawPeople, DetectorKey.maxPeopleRange.lowerBound),
                         DetectorKey.maxPeopleRange.upperBound)

        if poseOn {
            if poseTask == nil || loadedPoseVariant != variant || loadedPoseCount != people {
                setupPose(variant: variant, peopleCount: people)
            }
        } else if poseTask != nil {
            teardownPose()
        }

        if faceOn {
            if faceTask == nil || loadedFaceCount != people {
                setupFace(peopleCount: people)
            }
        } else if faceTask != nil {
            teardownFace()
        }

        if handOn {
            if handTask == nil || loadedHandCount != people {
                setupHand(peopleCount: people)
            }
        } else if handTask != nil {
            teardownHand()
        }

        if sceneOn {
            if sceneTask == nil { setupScene() }
        } else if sceneTask != nil {
            teardownScene()
        }
    }

    // MARK: - Setup

    private func setupPose(variant: PoseModelVariant, peopleCount: Int) {
        guard let path = Bundle.main.path(forResource: variant.bundleResourceName,
                                          ofType: "task") else {
            print("[MLPipeline] \(variant.bundleResourceName).task not in bundle — pose disabled")
            poseTask = nil
            loadedPoseVariant = nil
            loadedPoseCount = nil
            return
        }
        let opts = PoseLandmarkerOptions()
        opts.baseOptions.modelAssetPath = path
        opts.runningMode = .liveStream
        opts.poseLandmarkerLiveStreamDelegate = poseDelegate
        opts.numPoses = peopleCount
        do {
            poseTask = try PoseLandmarker(options: opts)
            loadedPoseVariant = variant
            loadedPoseCount = peopleCount
        } catch {
            poseTask = nil
            loadedPoseVariant = nil
            loadedPoseCount = nil
            setError("Pose setup failed: \(error.localizedDescription)")
        }
    }

    private func setupFace(peopleCount: Int) {
        guard let path = Bundle.main.path(forResource: "face_landmarker",
                                          ofType: "task") else {
            print("[MLPipeline] face_landmarker.task not in bundle — face disabled")
            faceTask = nil
            loadedFaceCount = nil
            return
        }
        let opts = FaceLandmarkerOptions()
        opts.baseOptions.modelAssetPath = path
        opts.runningMode = .liveStream
        opts.faceLandmarkerLiveStreamDelegate = faceDelegate
        opts.numFaces = peopleCount
        do {
            faceTask = try FaceLandmarker(options: opts)
            loadedFaceCount = peopleCount
        } catch {
            faceTask = nil
            loadedFaceCount = nil
            setError("Face setup failed: \(error.localizedDescription)")
        }
    }

    private func setupHand(peopleCount: Int) {
        guard let path = Bundle.main.path(forResource: "hand_landmarker",
                                          ofType: "task") else {
            print("[MLPipeline] hand_landmarker.task not in bundle — hand disabled")
            handTask = nil
            loadedHandCount = nil
            return
        }
        let opts = HandLandmarkerOptions()
        opts.baseOptions.modelAssetPath = path
        opts.runningMode = .liveStream
        opts.handLandmarkerLiveStreamDelegate = handDelegate
        opts.numHands = peopleCount * 2
        do {
            handTask = try HandLandmarker(options: opts)
            loadedHandCount = peopleCount
        } catch {
            handTask = nil
            loadedHandCount = nil
            setError("Hand setup failed: \(error.localizedDescription)")
        }
    }

    private func setupScene() {
        guard let path = Bundle.main.path(forResource: "image_scene",
                                          ofType: "tflite") else {
            print("[MLPipeline] image_scene.tflite not in bundle — scene disabled")
            sceneTask = nil
            return
        }
        let opts = ImageClassifierOptions()
        opts.baseOptions.modelAssetPath = path
        opts.runningMode = .liveStream
        opts.imageClassifierLiveStreamDelegate = sceneDelegate
        opts.maxResults = 1
        opts.scoreThreshold = 0.4  // hide low-confidence noise
        do {
            sceneTask = try ImageClassifier(options: opts)
        } catch {
            sceneTask = nil
            setError("Scene setup failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Teardown

    private func teardownPose() {
        poseTask = nil
        loadedPoseVariant = nil
        loadedPoseCount = nil
        poseShapes = []
        poseCount = 0
        publishShapes()
    }

    private func teardownFace() {
        faceTask = nil
        loadedFaceCount = nil
        faceShapes = []
        faceCount = 0
        publishShapes()
    }

    private func teardownHand() {
        handTask = nil
        loadedHandCount = nil
        handShapes = []
        handCount = 0
        publishShapes()
    }

    private func teardownScene() {
        sceneTask = nil
        sceneLabel = nil
        publishShapes()
    }

    // MARK: - Frame processing (called from AVFoundation queue)

    func processFrame(_ pixelBuffer: CVPixelBuffer, timestamp: Int) {
        frameCount += 1
        let runLandmarks = frameCount % Self.landmarkFrameStride == 0
        let runScene = frameCount % Self.sceneFrameStride == 0
        guard runLandmarks || runScene else { return }
        guard let mpImage = try? MPImage(pixelBuffer: pixelBuffer) else { return }
        if runLandmarks {
            try? poseTask?.detectAsync(image: mpImage, timestampInMilliseconds: timestamp)
            try? faceTask?.detectAsync(image: mpImage, timestampInMilliseconds: timestamp)
            try? handTask?.detectAsync(image: mpImage, timestampInMilliseconds: timestamp)
        }
        if runScene {
            try? sceneTask?.classifyAsync(image: mpImage, timestampInMilliseconds: timestamp)
        }
    }

    func processCapture(_ image: UIImage, store: PhotoStore) {
        // Skeleton overlay is live-only; captured photos are saved as-is.
        isCapturing = true
        store.save(image, result: nil)
        isCapturing = false
    }

    // MARK: - Result handlers (called from MediaPipe's private queue)

    fileprivate func handlePoseResult(_ result: PoseLandmarkerResult?) {
        let count = result?.landmarks.count ?? 0
        let shapes = Self.shapesFromPose(result)
        DispatchQueue.main.async {
            self.poseShapes = shapes
            self.poseCount = count
            self.publishShapes()
        }
    }

    fileprivate func handleFaceResult(_ result: FaceLandmarkerResult?) {
        let count = result?.faceLandmarks.count ?? 0
        let shapes = Self.shapesFromFace(result)
        DispatchQueue.main.async {
            self.faceShapes = shapes
            self.faceCount = count
            self.publishShapes()
        }
    }

    fileprivate func handleHandResult(_ result: HandLandmarkerResult?) {
        let count = result?.landmarks.count ?? 0
        let shapes = Self.shapesFromHand(result)
        DispatchQueue.main.async {
            self.handShapes = shapes
            self.handCount = count
            self.publishShapes()
        }
    }

    fileprivate func handleSceneResult(_ result: ImageClassifierResult?) {
        let label = result?
            .classificationResult
            .classifications
            .first?
            .categories
            .first?
            .categoryName
        DispatchQueue.main.async {
            self.sceneLabel = label
            self.publishShapes()
        }
    }

    private func publishShapes() {
        overlayShapes = poseShapes + faceShapes + handShapes
        var parts: [String] = []
        if sceneTask != nil, let sceneLabel, !sceneLabel.isEmpty {
            parts.append(sceneLabel)
        }
        if poseTask != nil, poseCount > 0 {
            parts.append("\(poseCount) pose\(poseCount == 1 ? "" : "s")")
        }
        if faceTask != nil, faceCount > 0 {
            parts.append("\(faceCount) face\(faceCount == 1 ? "" : "s")")
        }
        if handTask != nil, handCount > 0 {
            parts.append("\(handCount) hand\(handCount == 1 ? "" : "s")")
        }
        latestResult = parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Shape generation

    private static func shapesFromPose(_ result: PoseLandmarkerResult?) -> [OverlayShape] {
        guard let result else { return [] }
        let connections = PoseLandmarker.poseLandmarks
        var shapes: [OverlayShape] = []
        for (index, lms) in result.landmarks.enumerated() {
            let color = Self.posePalette[index % Self.posePalette.count]
            for c in connections {
                let a = Int(c.start), b = Int(c.end)
                guard a < lms.count, b < lms.count,
                      Self.isVisible(lms[a]), Self.isVisible(lms[b]) else { continue }
                shapes.append(.line(from: Self.pt(lms[a]), to: Self.pt(lms[b]),
                                    color: color, width: 3))
            }
            for lm in lms where Self.isVisible(lm) {
                shapes.append(.point(at: Self.pt(lm), color: color, radius: 4))
            }
        }
        return shapes
    }

    private static func shapesFromFace(_ result: FaceLandmarkerResult?) -> [OverlayShape] {
        guard let result else { return [] }
        // Contours give a clean outline (eyes, brows, lips, oval); tesselation would draw 2k+ lines.
        let connections = FaceLandmarker.contoursConnections()
        var shapes: [OverlayShape] = []
        for lms in result.faceLandmarks {
            for c in connections {
                let a = Int(c.start), b = Int(c.end)
                guard a < lms.count, b < lms.count else { continue }
                shapes.append(.line(from: Self.pt(lms[a]), to: Self.pt(lms[b]),
                                    color: Self.faceColor, width: 1))
            }
        }
        return shapes
    }

    private static func shapesFromHand(_ result: HandLandmarkerResult?) -> [OverlayShape] {
        guard let result else { return [] }
        let connections = HandLandmarker.handConnections
        var shapes: [OverlayShape] = []
        for (index, lms) in result.landmarks.enumerated() {
            let color = Self.handPalette[index % Self.handPalette.count]
            for c in connections {
                let a = Int(c.start), b = Int(c.end)
                guard a < lms.count, b < lms.count else { continue }
                shapes.append(.line(from: Self.pt(lms[a]), to: Self.pt(lms[b]),
                                    color: color, width: 3))
            }
            for lm in lms {
                shapes.append(.point(at: Self.pt(lm), color: color, radius: 3))
            }
        }
        return shapes
    }

    private static func pt(_ lm: NormalizedLandmark) -> CGPoint {
        CGPoint(x: CGFloat(lm.x), y: CGFloat(lm.y))
    }

    private static func isVisible(_ lm: NormalizedLandmark) -> Bool {
        guard let v = lm.visibility?.floatValue else { return true }
        return v >= minVisibility
    }

    private func setError(_ message: String) {
        DispatchQueue.main.async {
            self.errorMessage = message
            self.showError = true
        }
    }
}

// MARK: - MediaPipe liveStream delegates

// Each detector gets its own delegate proxy: MediaPipe calls these on a private background
// queue, so the proxy hops shape-building to MLPipeline which then publishes on main.

private final class PoseDelegate: NSObject, PoseLandmarkerLiveStreamDelegate {
    weak var pipeline: MLPipeline?
    func poseLandmarker(_ poseLandmarker: PoseLandmarker,
                        didFinishDetection result: PoseLandmarkerResult?,
                        timestampInMilliseconds: Int,
                        error: Error?) {
        pipeline?.handlePoseResult(result)
    }
}

private final class FaceDelegate: NSObject, FaceLandmarkerLiveStreamDelegate {
    weak var pipeline: MLPipeline?
    func faceLandmarker(_ faceLandmarker: FaceLandmarker,
                        didFinishDetection result: FaceLandmarkerResult?,
                        timestampInMilliseconds: Int,
                        error: Error?) {
        pipeline?.handleFaceResult(result)
    }
}

private final class HandDelegate: NSObject, HandLandmarkerLiveStreamDelegate {
    weak var pipeline: MLPipeline?
    func handLandmarker(_ handLandmarker: HandLandmarker,
                        didFinishDetection result: HandLandmarkerResult?,
                        timestampInMilliseconds: Int,
                        error: Error?) {
        pipeline?.handleHandResult(result)
    }
}

private final class SceneDelegate: NSObject, ImageClassifierLiveStreamDelegate {
    weak var pipeline: MLPipeline?
    func imageClassifier(_ imageClassifier: ImageClassifier,
                         didFinishClassification result: ImageClassifierResult?,
                         timestampInMilliseconds: Int,
                         error: Error?) {
        pipeline?.handleSceneResult(result)
    }
}
