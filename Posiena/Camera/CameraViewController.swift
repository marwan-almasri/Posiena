import AVFoundation
import SwiftUI
import UIKit

// MARK: - SwiftUI wrapper

struct CameraPreviewWrapper: UIViewControllerRepresentable {
    @Binding var captureRequested: Bool
    @Binding var flipRequested: Bool
    var onFrame: ((CVPixelBuffer, Int) -> Void)?
    var onCapture: ((UIImage) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }

    func makeUIViewController(context: Context) -> CameraVC {
        let vc = CameraVC()
        vc.onFrame = onFrame
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: CameraVC, context: Context) {
        if captureRequested {
            vc.capturePhoto()
            DispatchQueue.main.async { captureRequested = false }
        }
        if flipRequested {
            vc.flipCamera()
            DispatchQueue.main.async { flipRequested = false }
        }
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, CameraVCDelegate {
        let onCapture: ((UIImage) -> Void)?

        init(onCapture: ((UIImage) -> Void)?) {
            self.onCapture = onCapture
        }

        func cameraVC(_ vc: CameraVC, didCapture image: UIImage) {
            onCapture?(image)
        }
    }
}

// MARK: - Delegate

protocol CameraVCDelegate: AnyObject {
    func cameraVC(_ vc: CameraVC, didCapture image: UIImage)
}

// MARK: - CameraVC

final class CameraVC: UIViewController {
    weak var delegate: CameraVCDelegate?
    var onFrame: ((CVPixelBuffer, Int) -> Void)?

    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.posiena.camera.frames", qos: .userInteractive)
    private var previewLayer: AVCaptureVideoPreviewLayer!

    // Default to front-facing for easy self-testing.
    private var currentPosition: AVCaptureDevice.Position = .front

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupSession()
        setupPreviewLayer()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sessionQueue.async { self.session.startRunning() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        session.stopRunning()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = view.bounds
    }

    // MARK: Session setup

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        addCameraInput(position: currentPosition)

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }

        videoOutput.setSampleBufferDelegate(self, queue: sessionQueue)
        videoOutput.alwaysDiscardsLateVideoFrames = true
        // MediaPipe requires 32BGRA for pixelBuffer-backed MPImage in liveStream mode.
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            applyVideoConnectionSettings()
        }

        session.commitConfiguration()
    }

    private func setupPreviewLayer() {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.insertSublayer(previewLayer, at: 0)
    }

    @discardableResult
    private func addCameraInput(position: AVCaptureDevice.Position) -> Bool {
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return false }
        session.addInput(input)
        return true
    }

    // Applies portrait orientation and mirroring to the data output's connection. Called after
    // every input change, since reconfiguring the session creates fresh connection objects.
    //
    // The preview layer auto-mirrors the front camera (selfie view), but the video data output
    // does not — `automaticallyAdjustsVideoMirroring` defaults to false on non-preview
    // connections. We mirror manually so MediaPipe sees the same image as the preview, which
    // keeps the skeleton coords aligned with what the user is seeing.
    private func applyVideoConnectionSettings() {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = (currentPosition == .front)
        }
    }

    // MARK: Capture

    func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    // MARK: Flip

    func flipCamera() {
        sessionQueue.async {
            let previousPosition = self.currentPosition
            let newPosition: AVCaptureDevice.Position = (previousPosition == .back) ? .front : .back

            self.session.beginConfiguration()
            for input in self.session.inputs {
                self.session.removeInput(input)
            }
            self.currentPosition = newPosition
            if !self.addCameraInput(position: newPosition) {
                // Fallback: re-add the previous camera so the session keeps running.
                self.currentPosition = previousPosition
                self.addCameraInput(position: previousPosition)
            }
            self.applyVideoConnectionSettings()
            self.session.commitConfiguration()
        }
    }
}

// MARK: - Video frame delegate

extension CameraVC: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timeMs = Int(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer)) * 1000)
        onFrame?(pixelBuffer, timeMs)
    }
}

// MARK: - Photo capture delegate

extension CameraVC: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard
            error == nil,
            let data = photo.fileDataRepresentation(),
            let image = UIImage(data: data)
        else { return }

        DispatchQueue.main.async {
            self.delegate?.cameraVC(self, didCapture: image)
        }
    }
}
