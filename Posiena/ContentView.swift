import SwiftUI

struct CameraTab: View {
    @StateObject private var pipeline = MLPipeline()
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var captureRequested = false
    @State private var flipRequested = false

    var body: some View {
        ZStack(alignment: .bottom) {
            CameraPreviewWrapper(
                captureRequested: $captureRequested,
                flipRequested: $flipRequested,
                onFrame: { pixelBuffer, timestamp in
                    pipeline.processFrame(pixelBuffer, timestamp: timestamp)
                },
                onCapture: { image in
                    pipeline.processCapture(image, store: photoStore)
                }
            )
            .ignoresSafeArea()

            OverlayView(shapes: pipeline.overlayShapes, imageAspect: 3.0 / 4.0)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 16) {
                if let result = pipeline.latestResult {
                    Text(result)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal)
                }

                ZStack {
                    Button {
                        captureRequested = true
                    } label: {
                        Circle()
                            .fill(.white)
                            .frame(width: 72, height: 72)
                            .overlay(Circle().stroke(Color.gray.opacity(0.4), lineWidth: 3))
                            .opacity(pipeline.isCapturing ? 0.5 : 1)
                    }
                    .disabled(pipeline.isCapturing)

                    HStack {
                        Spacer()
                        Button {
                            flipRequested = true
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 56, height: 56)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .padding(.trailing, 32)
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .alert("Error", isPresented: $pipeline.showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(pipeline.errorMessage ?? "Unknown error")
        }
    }
}
