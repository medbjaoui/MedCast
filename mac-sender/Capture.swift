import AVFoundation
import ScreenCaptureKit

final class Capture: NSObject, SCStreamOutput, SCStreamDelegate {
  let link: Link, video: Video, sound: Sound
  var stream: SCStream?
  let queue = DispatchQueue(label: "fr.medcast.video")
  init(_ link: Link, _ w: Int, _ h: Int, _ fps: Int, _ bits: Int) throws {
    self.link = link
    video = try Video(link, w, h, fps, bits)
    sound = Sound(link)
  }
  func start(_ filter: SCContentFilter, _ w: Int, _ h: Int, _ audio: Bool) async throws {
    let cfg = SCStreamConfiguration()
    cfg.width = w
    cfg.height = h
    cfg.queueDepth = 3
    if #available(macOS 14, *) {
      let size = filter.contentRect.size
      if size.width > 0 && size.height > 0 {
        let ratio = min(CGFloat(w) / size.width, CGFloat(h) / size.height)
        let dx = floor((CGFloat(w) - size.width * ratio) / 4) * 2
        let dy = floor((CGFloat(h) - size.height * ratio) / 4) * 2
        cfg.destinationRect = CGRect(
          x: dx, y: dy, width: CGFloat(w) - 2 * dx, height: CGFloat(h) - 2 * dy)
      }
    }
    cfg.minimumFrameInterval = CMTime(value: 1, timescale: Int32(video.fps))
    cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    cfg.showsCursor = true
    cfg.capturesAudio = audio
    cfg.sampleRate = 48000
    cfg.channelCount = 2
    cfg.excludesCurrentProcessAudio = true
    let s = SCStream(filter: filter, configuration: cfg, delegate: self)
    stream = s
    try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    if audio {
      try s.addStreamOutput(
        self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "fr.medcast.audio"))
    }
    try await s.startCapture()
  }
  func stop() async {
    try? await stream?.stopCapture()
    stream = nil
    queue.sync { video.finish() }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) { link.stop() }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard b.isValid, b.presentationTimeStamp.isNumeric else { return }
    do {
      if type == .audio {
        try sound.push(b)
      } else if let img = b.imageBuffer,
        let a = CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false)
          as? [[SCStreamFrameInfo: Any]],
        a.first?[.status] as? Int == SCFrameStatus.complete.rawValue
      {
        try video.push(img, b.presentationTimeStamp)
      }
    } catch { link.stop() }
  }
}
