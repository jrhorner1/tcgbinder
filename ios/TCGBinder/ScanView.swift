// Scan: identify a card from the camera or a photo. The camera sends frames to the core
// (POST /scan/frame) until two in a row read the same card, then looks it up
// (POST /scan); a photo is looked up directly. A match opens the add sheet.

import AVFoundation
import PhotosUI
import SwiftUI

struct ScanView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  var lot: Lot? = nil
  @State private var camera = Camera()
  @State private var say = "Fill the frame with the card"
  @State private var result: ScanResult?
  @State private var photo: PhotosPickerItem?
  @State private var adding: CatalogCard?
  @State private var error: String?
  @State private var looking = false

  struct ScanResult: Decodable {
    let read: String?
    let name: String?
    let exact: Bool?
    let note: String?
    let candidates: [CatalogCard]
    let owned: [Int]
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        if let result {
          List {
            Section {
              if let note = result.note, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
              ForEach(Array(result.candidates.enumerated()), id: \.element.id) { i, c in
                Button { adding = c } label: {
                  HStack(spacing: 12) {
                    Thumb(uri: c.image_uri, width: 44)
                    VStack(alignment: .leading) {
                      Text(c.name).foregroundStyle(.primary)
                      Text("\(c.set.uppercased()) \(c.collector_number) · \(c.set_name)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if result.owned.indices.contains(i), result.owned[i] > 0 { Text("own \(result.owned[i])").font(.caption).foregroundStyle(.secondary) }
                  }
                }
              }
              if result.candidates.isEmpty { Text("No card found. Try again with the card flat and in good light.") }
            } header: { Text(result.name.map { "Read: \($0)" } ?? "What was read") }
            Section { Button("Scan another") { self.result = nil; camera.resume() } }
          }
        } else {
          ZStack(alignment: .bottom) {
            if camera.available {
              CameraPreview(session: camera.session).ignoresSafeArea()
            } else {
              ContentUnavailableView("No camera", systemImage: "camera", description: Text("Choose a photo of the card instead."))
            }
            if camera.available || looking {
              Text(looking ? "Looking it up…" : say)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 24)
            }
          }
        }
        if let error { Text(error).foregroundStyle(.red).padding() }
      }
      .navigationTitle("Scan a card")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        ToolbarItem(placement: .primaryAction) {
          PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo", systemImage: "photo") }
        }
      }
      .sheet(item: $adding) { c in AddSheet(card: c, lot: lot) { _ in } }
      .onChange(of: photo) { _, item in
        guard let item else { return }
        Task {
          if let data = try? await item.loadTransferable(type: Data.self) { await identify(data) }
          photo = nil
        }
      }
      .task { await watch() }
      .onDisappear { camera.stop() }
    }
  }

  /// Reads camera frames until two in a row agree, then identifies the card.
  private func watch() async {
    await camera.start()
    var last = ""
    while !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(700))
      guard result == nil, !looking, let jpeg = camera.latestJPEG() else { continue }
      struct Frame: Decodable { let key: String; let complete: Bool; let lines: Int }
      guard let f = try? JSONDecoder().decode(Frame.self, from: try await model.core.request("POST", model.gamePath("/scan/frame"), body: jpeg)) else { continue }
      if f.complete && f.key == last {
        camera.pause()
        await identify(jpeg)
        last = ""
        continue
      }
      last = f.complete ? f.key : ""
      say = f.complete ? "Hold still…" : f.lines > 0 ? "Getting closer — keep the card flat and in the light" : "Fill the frame with the card"
    }
  }

  private func identify(_ image: Data) async {
    looking = true
    defer { looking = false }
    do {
      result = try JSONDecoder().decode(ScanResult.self, from: try await model.core.request("POST", model.gamePath("/scan"), body: image))
      error = nil
    } catch {
      self.error = error.localizedDescription
      camera.resume()
    }
  }
}

/// The back camera, keeping its latest frame for the scanner.
@Observable
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
  let session = AVCaptureSession()
  private(set) var available = true
  private let queue = DispatchQueue(label: "tcgbinder.camera")
  private let lock = NSLock()
  private var latest: CIImage?
  private var paused = false
  private let context = CIContext()

  func start() async {
    guard await AVCaptureDevice.requestAccess(for: .video),
          let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
          let input = try? AVCaptureDeviceInput(device: device) else {
      available = false
      return
    }
    queue.async { [self] in
      session.beginConfiguration()
      session.sessionPreset = .high
      if session.canAddInput(input) { session.addInput(input) }
      let output = AVCaptureVideoDataOutput()
      output.alwaysDiscardsLateVideoFrames = true
      output.setSampleBufferDelegate(self, queue: queue)
      if session.canAddOutput(output) { session.addOutput(output) }
      output.connection(with: .video)?.videoRotationAngle = 90 // portrait
      session.commitConfiguration()
      session.startRunning()
    }
  }

  func stop() { queue.async { [self] in session.stopRunning() } }
  func pause() { lock.withLock { paused = true } }
  func resume() { lock.withLock { paused = false; latest = nil } }

  func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
    lock.withLock { if !paused { latest = CIImage(cvPixelBuffer: buffer) } }
  }

  /// The latest frame as a JPEG, or nil (none yet, or paused).
  func latestJPEG() -> Data? {
    guard let image = lock.withLock({ paused ? nil : latest }) else { return nil }
    return context.jpegRepresentation(of: image, colorSpace: CGColorSpaceCreateDeviceRGB(), options: [:])
  }
}

/// What the camera sees.
struct CameraPreview: UIViewRepresentable {
  let session: AVCaptureSession

  final class Preview: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
  }

  func makeUIView(context: Context) -> Preview {
    let v = Preview()
    v.preview.session = session
    v.preview.videoGravity = .resizeAspectFill
    return v
  }

  func updateUIView(_ v: Preview, context: Context) {}
}
