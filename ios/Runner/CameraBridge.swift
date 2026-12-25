import AVFoundation
import CoreMotion
import Flutter
import Photos
import UIKit

/// AVFoundation behind the `app.manualcamera/camera` channel.
final class CameraBridge: NSObject, FlutterStreamHandler, FlutterTexture,
  AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate
{
  private let textures: FlutterTextureRegistry
  private let queue = DispatchQueue(label: "camera")
  private let frameQueue = DispatchQueue(label: "camera.frames")
  private let motion = CMMotionManager()
  private var events: FlutterEventSink?
  private var session: AVCaptureSession?
  private var device: AVCaptureDevice?
  private var photoOutput: AVCapturePhotoOutput?
  private var textureId: Int64?
  private var raw = false
  private var plan: [String: Any] = [:]
  private var pendingShot: FlutterResult?
  private var meterTimer: Timer?
  private var photoOrientation = AVCaptureVideoOrientation.portrait
  private var lastFrame = CFTimeInterval(0)
  private let bufferLock = NSLock()
  private var latestBuffer: CVPixelBuffer?

  init(registrar: FlutterPluginRegistrar) {
    textures = registrar.textures()
    super.init()
    let channel = FlutterMethodChannel(
      name: "app.manualcamera/camera", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    FlutterEventChannel(name: "app.manualcamera/events", binaryMessenger: registrar.messenger())
      .setStreamHandler(self)
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(interrupted), name: .AVCaptureSessionWasInterrupted, object: nil)
    center.addObserver(
      self, selector: #selector(failed), name: .AVCaptureSessionRuntimeError, object: nil)
  }

  func onListen(withArguments arguments: Any?, eventSink: @escaping FlutterEventSink) -> FlutterError? {
    events = eventSink
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    events = nil
    return nil
  }

  private func emit(_ event: [String: Any]) {
    DispatchQueue.main.async { self.events?(event) }
  }

  private func reply(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async { result(value) }
  }

  private func fail(_ result: @escaping FlutterResult, _ code: String, _ message: String? = nil) {
    reply(result, FlutterError(code: code, message: message, details: nil))
  }

  @objc private func interrupted(_ note: Notification) {
    let value = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
    if value == AVCaptureSession.InterruptionReason.videoDeviceInUseByAnotherClient.rawValue {
      emit(["type": "error", "code": "in_use"])
    }
  }

  @objc private func failed(_ note: Notification) {
    emit(["type": "error", "code": "camera"])
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "permission":
      AVCaptureDevice.requestAccess(for: .video) { self.reply(result, $0) }
    case "lenses":
      queue.async { self.reply(result, self.lenses()) }
    case "open":
      let id = args["id"] as? String ?? ""
      let wantsRaw = args["raw"] as? Bool ?? false
      UIApplication.shared.isIdleTimerDisabled = true
      startSensors()
      queue.async { self.open(id: id, raw: wantsRaw, result: result) }
    case "apply":
      queue.async {
        self.plan = args["plan"] as? [String: Any] ?? [:]
        self.applyPreview()
        self.reply(result, nil)
      }
    case "capture":
      queue.async { self.capture(args["plan"] as? [String: Any] ?? [:], result) }
    case "close":
      UIApplication.shared.isIdleTimerDisabled = false
      stopSensors()
      queue.async {
        self.close()
        self.reply(result, nil)
      }
    case "volumeShutter":
      // iOS offers no supported way to take over the volume buttons on iOS 15.
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func devices() -> [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera],
      mediaType: .video, position: .unspecified
    ).devices
  }

  /// Keys match LensInfo.fromMap. Ranges depend on the active format, so the
  /// device must already be attached to a photo session.
  private func describe(_ device: AVCaptureDevice, _ output: AVCapturePhotoOutput) -> [String: Any] {
    let format = device.activeFormat
    var map: [String: Any] = [
      "id": device.uniqueID,
      "facing": device.position == .front ? "front" : "back",
      "aperture": Double(device.lensAperture),
      "raw": bayerFormat(output) != nil,
      "focusUnit": "position",
    ]
    switch device.deviceType {
    case .builtInUltraWideCamera: map["kind"] = "ultraWide"
    case .builtInTelephotoCamera: map["kind"] = "telephoto"
    default: map["kind"] = "wide"
    }
    if device.isExposureModeSupported(.custom) {
      map["shutterNs"] = [
        format.minExposureDuration.seconds * 1e9, format.maxExposureDuration.seconds * 1e9,
      ]
      map["iso"] = [Double(format.minISO), Double(format.maxISO)]
    }
    if device.isLockingFocusWithCustomLensPositionSupported {
      map["focus"] = [0.0, 1.0]
    }
    if device.isExposureModeSupported(.continuousAutoExposure) {
      map["ev"] = [Double(device.minExposureTargetBias), Double(device.maxExposureTargetBias)]
      map["evStep"] = 1.0 / 3.0
    }
    if device.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
      map["manualWb"] = true
      map["maxWbGain"] = Double(device.maxWhiteBalanceGain)
    }
    return map
  }

  private func bayerFormat(_ output: AVCapturePhotoOutput) -> OSType? {
    output.availableRawPhotoPixelFormatTypes.first { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
  }

  private func lenses() -> [[String: Any]] {
    devices().compactMap { device in
      let probe = AVCaptureSession()
      let output = AVCapturePhotoOutput()
      probe.beginConfiguration()
      probe.sessionPreset = .photo
      guard let input = try? AVCaptureDeviceInput(device: device), probe.canAddInput(input),
        probe.canAddOutput(output)
      else { return nil }
      probe.addInput(input)
      probe.addOutput(output)
      probe.commitConfiguration()
      return describe(device, output)
    }
  }

  private func open(id: String, raw: Bool, result: @escaping FlutterResult) {
    close()
    guard let device = devices().first(where: { $0.uniqueID == id }) else {
      return fail(result, "camera")
    }
    let session = AVCaptureSession()
    let photo = AVCapturePhotoOutput()
    let video = AVCaptureVideoDataOutput()
    video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    video.alwaysDiscardsLateVideoFrames = true
    video.setSampleBufferDelegate(self, queue: frameQueue)
    session.beginConfiguration()
    session.sessionPreset = .photo
    do {
      let input = try AVCaptureDeviceInput(device: device)
      guard session.canAddInput(input), session.canAddOutput(photo) else {
        session.commitConfiguration()
        return fail(result, "camera")
      }
      session.addInput(input)
      session.addOutput(photo)
      guard session.canAddOutput(video) else {
        session.commitConfiguration()
        return fail(result, "camera")
      }
      session.addOutput(video)
    } catch {
      session.commitConfiguration()
      return fail(result, "in_use", error.localizedDescription)
    }
    if let connection = video.connection(with: .video) {
      if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
      if connection.isVideoMirroringSupported {
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = device.position == .front
      }
    }
    session.commitConfiguration()
    self.session = session
    self.device = device
    self.photoOutput = photo
    self.raw = raw && bayerFormat(photo) != nil
    self.plan = [:]
    session.startRunning()
    let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
    let lens = describe(device, photo)
    DispatchQueue.main.async {
      let texture = self.textures.register(self)
      self.textureId = texture
      self.meterTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
        self?.meter()
      }
      result([
        "textureId": texture,
        "width": Int(size.height),
        "height": Int(size.width),
        "lens": lens,
      ])
    }
  }

  private func close() {
    session?.stopRunning()
    session = nil
    device = nil
    photoOutput = nil
    if let shot = pendingShot {
      pendingShot = nil
      fail(shot, "camera")
    }
    bufferLock.lock()
    latestBuffer = nil
    bufferLock.unlock()
    DispatchQueue.main.async {
      self.meterTimer?.invalidate()
      self.meterTimer = nil
      if let texture = self.textureId { self.textures.unregisterTexture(texture) }
      self.textureId = nil
    }
  }

  private func meter() {
    queue.async {
      guard let device = self.device else { return }
      var event: [String: Any] = ["type": "meter"]
      if device.exposureMode != .custom {
        event["shutterNs"] = device.exposureDuration.seconds * 1e9
        event["iso"] = Double(device.iso)
      }
      if device.focusMode != .locked { event["focus"] = Double(device.lensPosition) }
      self.emit(event)
    }
  }

  private func number(_ plan: [String: Any], _ key: String) -> Double? {
    (plan[key] as? NSNumber)?.doubleValue
  }

  /// Dart already limits these values; the clamp here only guards against a
  /// format change, because an out of range value raises an exception.
  private func setExposure(
    _ device: AVCaptureDevice, ns: Double, iso: Double, done: ((CMTime) -> Void)? = nil
  ) {
    let format = device.activeFormat
    var duration = CMTime(value: CMTimeValue(ns), timescale: 1_000_000_000)
    duration = CMTimeMaximum(
      format.minExposureDuration, CMTimeMinimum(format.maxExposureDuration, duration))
    let sensitivity = max(format.minISO, min(format.maxISO, Float(iso)))
    device.setExposureModeCustom(duration: duration, iso: sensitivity, completionHandler: done)
  }

  private func applyPreview() {
    guard let device = device, (try? device.lockForConfiguration()) != nil else { return }
    defer { device.unlockForConfiguration() }

    if let ns = number(plan, "previewShutterNs"), let iso = number(plan, "previewIso"),
      device.isExposureModeSupported(.custom)
    {
      setExposure(device, ns: ns, iso: iso)
    } else if device.isExposureModeSupported(.continuousAutoExposure) {
      device.exposureMode = .continuousAutoExposure
      let bias = Float(number(plan, "evBias") ?? 0)
      device.setExposureTargetBias(
        max(device.minExposureTargetBias, min(device.maxExposureTargetBias, bias)),
        completionHandler: nil)
    }

    if let focus = number(plan, "focus"), device.isLockingFocusWithCustomLensPositionSupported {
      device.setFocusModeLocked(lensPosition: max(0, min(1, Float(focus))), completionHandler: nil)
    } else if device.isFocusModeSupported(.continuousAutoFocus) {
      device.focusMode = .continuousAutoFocus
    }

    if let kelvin = number(plan, "kelvin"), device.isLockingWhiteBalanceWithCustomDeviceGainsSupported
    {
      var gains = device.deviceWhiteBalanceGains(
        for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
          temperature: Float(kelvin), tint: 0))
      let top = device.maxWhiteBalanceGain
      gains.redGain = max(1, min(top, gains.redGain))
      gains.greenGain = max(1, min(top, gains.greenGain))
      gains.blueGain = max(1, min(top, gains.blueGain))
      device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
    } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
      device.whiteBalanceMode = .continuousAutoWhiteBalance
    }
  }

  private func capture(_ shot: [String: Any], _ result: @escaping FlutterResult) {
    guard let device = device, photoOutput != nil, session?.isRunning == true else {
      return fail(result, "camera")
    }
    if pendingShot != nil { return fail(result, "busy") }
    pendingShot = result
    plan = shot
    // The preview uses a shorter exposure, so set the real one before the shot.
    if let ns = number(shot, "shutterNs"), let iso = number(shot, "iso"),
      device.isExposureModeSupported(.custom), (try? device.lockForConfiguration()) != nil
    {
      setExposure(device, ns: ns, iso: iso) { _ in self.queue.async { self.takePhoto() } }
      device.unlockForConfiguration()
    } else {
      takePhoto()
    }
  }

  private func takePhoto() {
    guard pendingShot != nil, let output = photoOutput else { return }
    let settings: AVCapturePhotoSettings
    if raw, let format = bayerFormat(output) {
      settings = AVCapturePhotoSettings(rawPixelFormatType: format)
    } else {
      settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
    }
    settings.flashMode = .off
    if let connection = output.connection(with: .video), connection.isVideoOrientationSupported {
      connection.videoOrientation = photoOrientation
    }
    output.capturePhoto(with: settings, delegate: self)
  }

  func photoOutput(
    _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?
  ) {
    let data = error == nil ? photo.fileDataRepresentation() : nil
    let isRaw = photo.isRawPhoto
    queue.async {
      guard let result = self.pendingShot else { return }
      self.pendingShot = nil
      self.applyPreview()
      guard let data = data else { return self.fail(result, "camera", error?.localizedDescription) }
      self.save(data, raw: isRaw, result)
    }
  }

  private func save(_ data: Data, raw: Bool, _ result: @escaping FlutterResult) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        return self.fail(result, "save_denied")
      }
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
      let name = "IMG_\(formatter.string(from: Date())).\(raw ? "dng" : "jpg")"
      PHPhotoLibrary.shared().performChanges {
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = name
        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: options)
      } completionHandler: { saved, error in
        if saved {
          self.reply(result, name)
        } else {
          self.fail(result, "save_failed", error?.localizedDescription)
        }
      }
    }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    bufferLock.lock()
    defer { bufferLock.unlock() }
    return latestBuffer.map { Unmanaged.passRetained($0) }
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    bufferLock.lock()
    latestBuffer = buffer
    bufferLock.unlock()
    DispatchQueue.main.async {
      if let texture = self.textureId { self.textures.textureFrameAvailable(texture) }
    }
    let now = CACurrentMediaTime()
    if now - lastFrame < 0.12 { return }
    lastFrame = now
    sendLuma(buffer)
  }

  /// Sends a small brightness image for the histogram and focus peaking. The
  /// connection already delivers it upright and mirrored.
  private func sendLuma(_ buffer: CVPixelBuffer) {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
    let pixels = base.assumingMemoryBound(to: UInt8.self)
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    let step = max(1, CVPixelBufferGetWidth(buffer) / 160)
    let width = CVPixelBufferGetWidth(buffer) / step
    let height = CVPixelBufferGetHeight(buffer) / step
    var luma = Data(count: width * height)
    for y in 0..<height {
      for x in 0..<width {
        let p = y * step * stride + x * step * 4
        let value = Int(pixels[p]) * 29 + Int(pixels[p + 1]) * 150 + Int(pixels[p + 2]) * 77
        luma[y * width + x] = UInt8(value >> 8)
      }
    }
    emit([
      "type": "frame", "bytes": FlutterStandardTypedData(bytes: luma), "width": width,
      "height": height, "rotation": 0, "mirrored": false,
    ])
  }

  private func startSensors() {
    guard motion.isAccelerometerAvailable else { return }
    motion.accelerometerUpdateInterval = 0.1
    motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
      guard let self = self, let a = data?.acceleration else { return }
      if abs(a.x) > 0.6 {
        self.photoOrientation = a.x < 0 ? .landscapeRight : .landscapeLeft
      } else if abs(a.y) > 0.6 {
        self.photoOrientation = a.y < 0 ? .portrait : .portraitUpsideDown
      }
      // Same sign and unit as the Android accelerometer.
      self.events?(["type": "level", "x": -a.x * 9.81, "y": -a.y * 9.81])
    }
  }

  private func stopSensors() {
    motion.stopAccelerometerUpdates()
  }
}
