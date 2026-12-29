import AVFoundation
import Accelerate
import Flutter
import MediaPipeTasksVision
import UIKit

final class MotionPoseBridge: NSObject, FlutterPlugin {
  private static let channelName = "com.parkiwell.app/motion_pose"

  private let worker = DispatchQueue(
    label: "com.parkiwell.app.motion-pose",
    qos: .userInitiated
  )
  private var poseLandmarker: PoseLandmarker?
  private var gpuModelPath: String?
  #if targetEnvironment(simulator)
  // The Metal delegate can abort the simulator process during inference.
  private var useCPU = true
  #else
  private var useCPU = false
  #endif
  private var disposed = false
  private let videoAnalysis = VideoPoseAnalysis()

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = MotionPoseBridge()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.publish(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "initialize":
      initialize(call, result: result)
    case "detect":
      detect(call, result: result)
    case "dispose":
      dispose(result: result)
    case "startVideoAnalysis":
      videoAnalysis.start(call, result: result)
    case "nextVideoAnalysisChunk":
      videoAnalysis.nextChunk(call, result: result)
    case "cancelVideoAnalysis":
      videoAnalysis.cancel(call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    videoAnalysis.cancelCurrent()
    worker.sync {
      poseLandmarker = nil
      gpuModelPath = nil
      disposed = true
    }
  }

  private func initialize(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard
      let arguments = call.arguments as? [String: Any],
      let modelPath = arguments["modelPath"] as? String,
      !modelPath.isEmpty
    else {
      result(
        FlutterError(
          code: "INVALID_ARGUMENTS",
          message: "A pose model path is required.",
          details: nil
        )
      )
      return
    }

    worker.async { [weak self] in
      guard let self else { return }
      do {
        self.poseLandmarker = nil
        self.gpuModelPath = nil
        if !self.useCPU {
          do {
            self.poseLandmarker = try makePoseLandmarker(
              modelPath: modelPath,
              delegate: .GPU,
              runningMode: .image
            )
            self.gpuModelPath = modelPath
          } catch {
            self.useCPU = true
          }
        }
        if self.useCPU {
          self.poseLandmarker = try makePoseLandmarker(
            modelPath: modelPath,
            delegate: .CPU,
            runningMode: .image
          )
        }
        self.disposed = false
        Self.succeed(result, value: nil)
      } catch {
        Self.fail(result, code: "INITIALIZATION_FAILED", error: error)
      }
    }
  }

  private func detectPose(_ image: MPImage) throws -> PoseLandmarkerResult {
    guard let landmarker = poseLandmarker, !disposed else {
      throw MotionPoseError.notInitialized
    }
    do {
      return try landmarker.detect(image: image)
    } catch {
      guard let modelPath = gpuModelPath else { throw error }
      gpuModelPath = nil
      useCPU = true
      poseLandmarker = nil
      let cpu = try makePoseLandmarker(
        modelPath: modelPath,
        delegate: .CPU,
        runningMode: .image
      )
      poseLandmarker = cpu
      return try cpu.detect(image: image)
    }
  }

  private func detect(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard
      let arguments = call.arguments as? [String: Any],
      let planeData = arguments["planes"] as? [FlutterStandardTypedData],
      let rowStrides = arguments["rowStrides"] as? [Int],
      let width = arguments["width"] as? Int,
      let height = arguments["height"] as? Int,
      let format = arguments["format"] as? String,
      let rotationDegrees = arguments["rotationDegrees"] as? Int,
      let timestampMs = arguments["timestampMs"] as? Int,
      !planeData.isEmpty,
      !rowStrides.isEmpty
    else {
      result(
        FlutterError(
          code: "INVALID_ARGUMENTS",
          message: "Incomplete camera frame metadata.",
          details: nil
        )
      )
      return
    }

    worker.async { [weak self] in
      do {
        guard let self, self.poseLandmarker != nil, !self.disposed else {
          throw MotionPoseError.notInitialized
        }
        guard format == "bgra8888" else {
          throw MotionPoseError.unsupportedFormat(format)
        }
        let image = try Self.makeImage(
          data: planeData[0].data,
          width: width,
          height: height,
          bytesPerRow: rowStrides[0]
        )
        let mpImage = try MPImage(
          uiImage: image,
          orientation: Self.orientation(for: rotationDegrees)
        )
        let started = ProcessInfo.processInfo.systemUptime
        let detection = try self.detectPose(mpImage)
        let inferenceMs =
          (ProcessInfo.processInfo.systemUptime - started) * 1_000
        let response = poseDetectionMap(
          detection,
          timestampMs: timestampMs,
          inferenceMs: inferenceMs
        )
        Self.succeed(result, value: response)
      } catch {
        Self.fail(result, code: "DETECTION_FAILED", error: error)
      }
    }
  }

  private func dispose(result: @escaping FlutterResult) {
    worker.async { [weak self] in
      self?.poseLandmarker = nil
      self?.gpuModelPath = nil
      self?.disposed = true
      Self.succeed(result, value: nil)
    }
  }

  private static func makeImage(
    data: Data,
    width: Int,
    height: Int,
    bytesPerRow: Int
  ) throws -> UIImage {
    guard width > 0, height > 0, bytesPerRow >= width * 4 else {
      throw MotionPoseError.invalidFrame
    }
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo(
      rawValue:
        CGBitmapInfo.byteOrder32Little.rawValue
        | CGImageAlphaInfo.premultipliedFirst.rawValue
    )
    guard
      let provider = CGDataProvider(data: data as CFData),
      let image = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: bitmapInfo,
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    else {
      throw MotionPoseError.invalidFrame
    }
    return UIImage(cgImage: image)
  }

  private static func orientation(
    for degrees: Int
  ) -> UIImage.Orientation {
    switch ((degrees % 360) + 360) % 360 {
    case 90:
      return .right
    case 180:
      return .down
    case 270:
      return .left
    default:
      return .up
    }
  }

  fileprivate static func succeed(
    _ result: @escaping FlutterResult,
    value: Any?
  ) {
    DispatchQueue.main.async {
      result(value)
    }
  }

  fileprivate static func fail(
    _ result: @escaping FlutterResult,
    code: String,
    error: Error
  ) {
    DispatchQueue.main.async {
      result(
        FlutterError(
          code: code,
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }
}

private enum MotionPoseError: LocalizedError {
  case invalidFrame
  case notInitialized
  case unsupportedFormat(String)

  var errorDescription: String? {
    switch self {
    case .invalidFrame:
      return "The camera frame could not be decoded."
    case .notInitialized:
      return "The motion pose runtime is not initialized."
    case .unsupportedFormat(let format):
      return "Unsupported iOS camera format: \(format)"
    }
  }
}

private func makePoseLandmarker(
  modelPath: String,
  delegate: Delegate,
  runningMode: RunningMode,
  people: Int = 2
) throws -> PoseLandmarker {
  let options = PoseLandmarkerOptions()
  options.baseOptions.modelAssetPath = modelPath
  options.baseOptions.delegate = delegate
  options.runningMode = runningMode
  options.numPoses = people
  options.minPoseDetectionConfidence = 0.5
  options.minPosePresenceConfidence = 0.5
  options.minTrackingConfidence = 0.5
  return try PoseLandmarker(options: options)
}

/// Encodes a detection for Dart. The first person is at the top level and any
/// further people are listed, in the same format, under `others`.
private func poseDetectionMap(
  _ detection: PoseLandmarkerResult,
  timestampMs: Int,
  inferenceMs: Double
) -> [String: Any?] {
  func person(_ index: Int) -> [String: Any?] {
    let landmarks = detection.landmarks[index]
    func encode(
      _ x: Float, _ y: Float, _ z: Float, _ position: Int
    ) -> [String: Double] {
      [
        "x": Double(x),
        "y": Double(y),
        "z": Double(z),
        "visibility": landmarks[position].visibility?.doubleValue ?? 0,
        "presence": landmarks[position].presence?.doubleValue ?? 0,
      ]
    }
    let world =
      index < detection.worldLandmarks.count
      ? detection.worldLandmarks[index] : nil
    return [
      "landmarks": landmarks.enumerated().map { position, point in
        encode(point.x, point.y, point.z, position)
      },
      "worldLandmarks": world?.enumerated().map { position, point in
        encode(point.x, point.y, point.z, position)
      },
    ]
  }

  var response: [String: Any?] =
    detection.landmarks.isEmpty
    ? ["landmarks": nil, "worldLandmarks": nil] : person(0)
  response["timestampMs"] = timestampMs
  response["inferenceMs"] = inferenceMs
  response["poseCount"] = detection.landmarks.count
  if detection.landmarks.count > 1 {
    response["others"] = (1..<detection.landmarks.count).map(person)
  }
  return response
}

/// Serves the video analysis channel methods.
///
/// Dart pulls one chunk at a time, so results never accumulate on the native
/// side and an abandoned analysis stops by itself. Only one job exists at a
/// time, and starting a new one cancels the previous one.
private final class VideoPoseAnalysis {
  private let worker = DispatchQueue(
    label: "com.parkiwell.app.motion-video",
    qos: .userInitiated
  )
  /// Used only on the main thread, which is where Flutter delivers calls.
  private var current: VideoPoseJob?

  func start(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let arguments = call.arguments as? [String: Any],
      let id = arguments["analysisId"] as? String,
      let path = arguments["path"] as? String,
      let modelPath = arguments["modelPath"] as? String,
      let targetFps = arguments["targetFps"] as? Int, targetFps > 0,
      let maxDurationMs = arguments["maxDurationMs"] as? Int, maxDurationMs > 0,
      let people = arguments["people"] as? Int, people > 0
    else {
      result(
        FlutterError(
          code: "INVALID_ARGUMENTS",
          message: "Incomplete video analysis request.",
          details: nil
        )
      )
      return
    }
    cancelCurrent()
    let job = VideoPoseJob(
      id: id,
      url: path.hasPrefix("file://")
        ? URL(string: path) ?? URL(fileURLWithPath: path)
        : URL(fileURLWithPath: path),
      modelPath: modelPath,
      targetFps: Double(targetFps),
      maxDurationMs: maxDurationMs,
      people: people
    )
    current = job
    run(job, result: result) { try job.open() }
  }

  func nextChunk(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let job = current, job.id == Self.id(of: call) else {
      Self.fail(result, .cancelled)
      return
    }
    run(job, result: result) { try job.nextChunk() }
  }

  func cancel(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if current?.id == Self.id(of: call) { cancelCurrent() }
    result(nil)
  }

  func cancelCurrent() {
    guard let job = current else { return }
    current = nil
    job.gate.cancel()
    worker.async { job.close() }
  }

  private func run(
    _ job: VideoPoseJob,
    result: @escaping FlutterResult,
    body: @escaping () throws -> [String: Any?]
  ) {
    worker.async {
      do {
        try job.gate.waitUntilRunnable()
        MotionPoseBridge.succeed(result, value: try body())
      } catch {
        job.close()
        Self.fail(result, error as? VideoPoseError ?? .model(error))
      }
    }
  }

  private static func id(of call: FlutterMethodCall) -> String? {
    (call.arguments as? [String: Any])?["analysisId"] as? String
  }

  private static func fail(
    _ result: @escaping FlutterResult,
    _ error: VideoPoseError
  ) {
    MotionPoseBridge.fail(result, code: error.code, error: error)
  }
}

private enum VideoPoseError: LocalizedError {
  case unreadable(Error?)
  case noVideoTrack
  case tooShort
  case cancelled
  case model(Error)

  var code: String {
    switch self {
    case .unreadable: return "UNREADABLE_FILE"
    case .noVideoTrack: return "NO_VIDEO_TRACK"
    case .tooShort: return "TOO_SHORT"
    case .cancelled: return "CANCELLED"
    case .model: return "MODEL_FAILED"
    }
  }

  var errorDescription: String? {
    switch self {
    case .unreadable(let cause):
      return cause?.localizedDescription ?? "The video file could not be read."
    case .noVideoTrack:
      return "The file has no video track."
    case .tooShort:
      return "The video is shorter than three seconds."
    case .cancelled:
      return "The analysis was cancelled."
    case .model(let cause):
      return cause.localizedDescription
    }
  }
}

/// Holds the cancel and background state that the worker checks per frame.
private final class VideoPoseGate {
  private let condition = NSCondition()
  private var cancelled = false
  private var inBackground: Bool
  private var backgroundEntries = 0
  private var observers: [NSObjectProtocol] = []

  /// Must be created on the main thread.
  init() {
    inBackground = UIApplication.shared.applicationState == .background
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification,
        object: nil,
        queue: nil
      ) { [weak self] _ in self?.setInBackground(true) },
      center.addObserver(
        forName: UIApplication.willEnterForegroundNotification,
        object: nil,
        queue: nil
      ) { [weak self] _ in self?.setInBackground(false) },
    ]
  }

  deinit {
    observers.forEach(NotificationCenter.default.removeObserver)
  }

  /// Number of times the app has entered the background.
  var interruptions: Int {
    condition.lock()
    defer { condition.unlock() }
    return backgroundEntries
  }

  func cancel() {
    condition.lock()
    cancelled = true
    condition.broadcast()
    condition.unlock()
  }

  /// iOS rejects GPU work and hardware decoding in the background, so the
  /// worker sleeps here until the app returns.
  func waitUntilRunnable() throws {
    condition.lock()
    defer { condition.unlock() }
    while inBackground && !cancelled { condition.wait() }
    if cancelled { throw VideoPoseError.cancelled }
  }

  private func setInBackground(_ value: Bool) {
    condition.lock()
    inBackground = value
    if value { backgroundEntries += 1 }
    condition.broadcast()
    condition.unlock()
  }
}

/// Decodes one video file and detects poses in it. Every method except the
/// initializer runs on the analysis queue.
///
/// Tracking a single person is faster and steadier than tracking several, but
/// it can follow a bystander. When one person is tracked, a second detector
/// therefore looks for two people once per second, and Dart compares them.
private final class VideoPoseJob {
  let id: String
  let gate = VideoPoseGate()

  /// Longest side of a decoded frame. The model crops people to 256 pixels,
  /// so larger frames only cost time.
  private static let maximumSide: CGFloat = 720
  private static let minimumDurationMs = 3_000
  private static let chunkSeconds = 0.25
  private static let maximumChunkFrames = 20
  private static let checkInterval = 1.0

  private let url: URL
  private let modelPath: String
  private let targetFps: Double
  private let maxDurationMs: Int
  private let people: Int

  private var asset: AVURLAsset?
  private var track: AVAssetTrack?
  private var reader: AVAssetReader?
  private var output: AVAssetReaderTrackOutput?
  private var readerInterruptions = 0
  private var landmarker: PoseLandmarker?
  private var checker: PoseLandmarker?
  private var usesGPU = false

  private var quarterTurns = 0
  private var rotatedPixels: CVPixelBuffer?
  private var decodedSize = CGSize.zero
  private var analyzedDurationMs = 0
  private var frameInterval = 0.0
  private var frameTolerance = 0.0
  private var lastSampleTime: CMTime?
  private var lastDetectedSeconds: Double?
  private var lastCheckedSeconds: Double?
  private var lastTimestampMs = -1
  private var reopenedWithoutProgress = false

  init(
    id: String,
    url: URL,
    modelPath: String,
    targetFps: Double,
    maxDurationMs: Int,
    people: Int
  ) {
    self.id = id
    self.url = url
    self.modelPath = modelPath
    self.targetFps = targetFps
    self.maxDurationMs = maxDurationMs
    self.people = people
  }

  func close() {
    reader?.cancelReading()
    reader = nil
    output = nil
    track = nil
    asset = nil
    landmarker = nil
    checker = nil
    rotatedPixels = nil
  }

  func open() throws -> [String: Any?] {
    let asset = AVURLAsset(url: url)
    guard asset.isReadable, !asset.tracks.isEmpty else {
      throw VideoPoseError.unreadable(nil)
    }
    guard let track = asset.tracks(withMediaType: .video).first else {
      throw VideoPoseError.noVideoTrack
    }
    self.asset = asset
    self.track = track

    let durationMs = Int(CMTimeRangeGetEnd(track.timeRange).seconds * 1_000)
    guard durationMs >= Self.minimumDurationMs else {
      throw VideoPoseError.tooShort
    }
    analyzedDurationMs = min(durationMs, maxDurationMs)

    // Keep every Nth source frame so that spacing stays even. The motion
    // engine estimates the sampling rate from the median frame interval.
    let sourceFps =
      track.nominalFrameRate > 0 ? Double(track.nominalFrameRate) : 30
    let stride = max(1, floor(sourceFps / targetFps + 0.01))
    frameInterval = stride / sourceFps
    frameTolerance = 0.5 / sourceFps

    // A mirroring transform is a horizontal flip applied after a rotation.
    // Detection runs on the rotated pixels only, which keeps the person's
    // left and right correct, and Dart flips the image coordinates.
    let transform = track.preferredTransform
    let displayedMirrored =
      transform.a * transform.d - transform.b * transform.c < 0
    let angle = atan2(
      transform.b,
      displayedMirrored ? -transform.a : transform.a
    )
    quarterTurns = (Int((angle / (.pi / 2)).rounded()) + 4) % 4

    let size = track.naturalSize
    let scale = min(1, Self.maximumSide / max(size.width, size.height, 1))
    decodedSize = CGSize(
      width: max(2, (size.width * scale / 2).rounded() * 2),
      height: max(2, (size.height * scale / 2).rounded() * 2)
    )

    try openReader()
    #if targetEnvironment(simulator)
    // The Metal delegate can abort the simulator process during inference.
    try openLandmarker(gpu: false)
    #else
    try openLandmarker(gpu: true)
    #endif

    let sideways = quarterTurns % 2 == 1
    return [
      "width": Double(sideways ? size.height : size.width),
      "height": Double(sideways ? size.width : size.height),
      "durationMs": durationMs,
      "analyzedDurationMs": analyzedDurationMs,
      "trimmed": durationMs > maxDurationMs,
      "displayedMirrored": displayedMirrored,
    ]
  }

  func nextChunk() throws -> [String: Any?] {
    let deadline = ProcessInfo.processInfo.systemUptime + Self.chunkSeconds
    var frames: [[String: Any?]] = []
    var done = false
    while !done, frames.count < Self.maximumChunkFrames,
      ProcessInfo.processInfo.systemUptime < deadline
    {
      try gate.waitUntilRunnable()
      try autoreleasepool {
        guard let sample = try nextSample() else {
          done = true
          return
        }
        if let frame = try detect(sample) { frames.append(frame) }
      }
    }
    if done {
      guard lastTimestampMs >= 0 else { throw VideoPoseError.unreadable(nil) }
      close()
    }
    return [
      "frames": frames,
      "progress": done
        ? 1 : Double(max(0, lastTimestampMs)) / Double(analyzedDurationMs),
      "done": done,
    ]
  }

  /// Returns the next decoded frame, or nil at the end of the video.
  private func nextSample() throws -> CMSampleBuffer? {
    while true {
      if let sample = output?.copyNextSampleBuffer() {
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        // Reopening starts at the last frame, which was already handled.
        if let last = lastSampleTime, time <= last { continue }
        lastSampleTime = time
        reopenedWithoutProgress = false
        return sample
      }
      guard let reader, reader.status == .failed else { return nil }
      // Entering the background interrupts the decoder. Continue from the
      // last frame once the app is active again.
      let interrupted =
        gate.interruptions != readerInterruptions
        || (reader.error as? AVError)?.code == .operationInterrupted
      guard interrupted, !reopenedWithoutProgress else {
        throw VideoPoseError.unreadable(reader.error)
      }
      try gate.waitUntilRunnable()
      reopenedWithoutProgress = true
      try openReader()
    }
  }

  private func openReader() throws {
    guard let asset, let track else { throw VideoPoseError.cancelled }
    readerInterruptions = gate.interruptions
    do {
      let reader = try AVAssetReader(asset: asset)
      reader.timeRange = CMTimeRange(
        start: lastSampleTime ?? .zero,
        end: CMTime(value: CMTimeValue(analyzedDurationMs), timescale: 1_000)
      )
      let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [
          kCVPixelBufferPixelFormatTypeKey as String:
            kCVPixelFormatType_32BGRA,
          kCVPixelBufferWidthKey as String: Int(decodedSize.width),
          kCVPixelBufferHeightKey as String: Int(decodedSize.height),
          kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
      )
      output.alwaysCopiesSampleData = false
      guard reader.canAdd(output) else { throw VideoPoseError.unreadable(nil) }
      reader.add(output)
      guard reader.startReading() else {
        throw VideoPoseError.unreadable(reader.error)
      }
      self.reader = reader
      self.output = output
    } catch let error as VideoPoseError {
      throw error
    } catch {
      throw VideoPoseError.unreadable(error)
    }
  }

  private func openLandmarker(gpu: Bool) throws {
    landmarker = nil
    checker = nil
    func open(_ delegate: Delegate) throws {
      landmarker = try makePoseLandmarker(
        modelPath: modelPath,
        delegate: delegate,
        runningMode: .video,
        people: people
      )
      if people == 1 {
        checker = try makePoseLandmarker(
          modelPath: modelPath,
          delegate: delegate,
          runningMode: .image
        )
      }
    }
    if gpu, (try? open(.GPU)) != nil {
      usesGPU = true
      return
    }
    usesGPU = false
    do {
      try open(.CPU)
    } catch {
      throw VideoPoseError.model(error)
    }
  }

  /// Detects the poses in a frame, or returns nil for a skipped frame.
  private func detect(_ sample: CMSampleBuffer) throws -> [String: Any?]? {
    let seconds = CMSampleBufferGetPresentationTimeStamp(sample).seconds
    if let last = lastDetectedSeconds,
      seconds < last + frameInterval - frameTolerance
    {
      return nil
    }
    guard let pixels = CMSampleBufferGetImageBuffer(sample) else { return nil }
    lastDetectedSeconds = seconds
    // MediaPipe requires strictly increasing timestamps.
    let timestampMs = max(
      lastTimestampMs + 1,
      Int((seconds * 1_000).rounded())
    )
    lastTimestampMs = timestampMs

    let needsCheck =
      people == 1
      && seconds >= (lastCheckedSeconds ?? -.infinity) + Self.checkInterval
    if needsCheck { lastCheckedSeconds = seconds }
    do {
      let image = try MPImage(pixelBuffer: try upright(pixels))
      func run() throws -> [String: Any?] {
        try detect(image, timestampMs: timestampMs, needsCheck: needsCheck)
      }
      do {
        return try run()
      } catch {
        // The GPU delegate can fail on its first frame or after the app was
        // in the background. A new CPU landmarker accepts any timestamp.
        guard usesGPU else { throw error }
        try gate.waitUntilRunnable()
        try openLandmarker(gpu: false)
        return try run()
      }
    } catch let error as VideoPoseError {
      throw error
    } catch {
      throw VideoPoseError.model(error)
    }
  }

  private func detect(
    _ image: MPImage,
    timestampMs: Int,
    needsCheck: Bool
  ) throws -> [String: Any?] {
    guard let landmarker else { throw VideoPoseError.cancelled }
    let started = ProcessInfo.processInfo.systemUptime
    let detection = try landmarker.detect(
      videoFrame: image,
      timestampInMilliseconds: timestampMs
    )
    var frame = poseDetectionMap(
      detection,
      timestampMs: timestampMs,
      inferenceMs: (ProcessInfo.processInfo.systemUptime - started) * 1_000
    )
    if needsCheck, let checker {
      frame["check"] = poseDetectionMap(
        try checker.detect(image: image),
        timestampMs: timestampMs,
        inferenceMs: 0
      )
    }
    return frame
  }

  /// Turns decoded pixels upright. MediaPipe can rotate its input itself, but
  /// in video mode it then loses the person after a few frames.
  private func upright(_ source: CVPixelBuffer) throws -> CVPixelBuffer {
    guard quarterTurns != 0 else { return source }
    let sideways = quarterTurns % 2 == 1
    let width = CVPixelBufferGetWidth(source)
    let height = CVPixelBufferGetHeight(source)
    if rotatedPixels == nil {
      CVPixelBufferCreate(
        nil,
        sideways ? height : width,
        sideways ? width : height,
        kCVPixelFormatType_32BGRA,
        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary,
        &rotatedPixels
      )
    }
    guard let target = rotatedPixels else { throw MotionPoseError.invalidFrame }

    CVPixelBufferLockBaseAddress(source, .readOnly)
    CVPixelBufferLockBaseAddress(target, [])
    defer {
      CVPixelBufferUnlockBaseAddress(target, [])
      CVPixelBufferUnlockBaseAddress(source, .readOnly)
    }
    func buffer(_ pixels: CVPixelBuffer) -> vImage_Buffer {
      vImage_Buffer(
        data: CVPixelBufferGetBaseAddress(pixels),
        height: vImagePixelCount(CVPixelBufferGetHeight(pixels)),
        width: vImagePixelCount(CVPixelBufferGetWidth(pixels)),
        rowBytes: CVPixelBufferGetBytesPerRow(pixels)
      )
    }
    var input = buffer(source)
    var output = buffer(target)
    // vImage counts quarter turns counterclockwise.
    let status = vImageRotate90_ARGB8888(
      &input,
      &output,
      UInt8(4 - quarterTurns),
      [0, 0, 0, 0],
      vImage_Flags(kvImageNoFlags)
    )
    guard status == kvImageNoError else { throw MotionPoseError.invalidFrame }
    return target
  }
}
