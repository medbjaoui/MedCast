import AVFoundation
import ScreenCaptureKit

@main struct TestTV {
  static func main() async throws {
    let ip = CommandLine.arguments[1]
    print("Découverte", discover())
    let link = try Link(ip: ip)
    try pair(link) {
      print("PIN ?")
      fflush(stdout)
      guard let pin = readLine(), pin.count == 4 else { throw Failure("PIN absent") }
      return pin
    }
    try link.text("720")
    if #available(macOS 14.4, *), CommandLine.arguments.contains("--window") {
      try await windowTest(link)
      return
    }
    let video = try Video(link, 1280, 720, 30, 4_000_000)
    let audio = Sound(link)
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    let start = ProcessInfo.processInfo.systemUptime
    for i in 0..<450 {
      let t = Double(i) / 30
      let wait = start + t - ProcessInfo.processInfo.systemUptime
      if wait > 0 { usleep(UInt32(wait * 1e6)) }
      var img: CVPixelBuffer?
      try check(
        CVPixelBufferCreate(
          nil, 1280, 720, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
          [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary, &img))
      CVPixelBufferLockBaseAddress(img!, [])
      let y = CVPixelBufferGetBaseAddressOfPlane(img!, 0)!
      let stride = CVPixelBufferGetBytesPerRowOfPlane(img!, 0)
      for r in 0..<720 {
        memset(y + r * stride, Int32(35 + r / 6), 1280)
        memset(y + r * stride + (i * 8) % 1200, 225, 80)
      }
      let uv = CVPixelBufferGetBaseAddressOfPlane(img!, 1)!.assumingMemoryBound(to: UInt16.self)
      for r in 0..<360 {
        (uv + r * CVPixelBufferGetBytesPerRowOfPlane(img!, 1) / 2).initialize(
          repeating: 0x5BA5, count: 640)
      }
      CVPixelBufferUnlockBaseAddress(img!, [])
      try video.push(img!, CMTime(value: Int64(i), timescale: 30))
      let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 1600)!
      pcm.frameLength = 1600
      for j in 0..<1600 {
        for ch in 0...1 {
          pcm.floatChannelData![ch][j] = i % 90 < 6 ? sin(Float(i * 1600 + j) * 0.0576) * 0.035 : 0
        }
      }
      try audio.encode(pcm, t)
      if i % 30 == 29 {
        let tick = ProcessInfo.processInfo.systemUptime
        try link.text("PING 0")
        let reply = try link.message()
        print(i, reply, "RTT", Int((ProcessInfo.processInfo.systemUptime - tick) * 1000))
        fflush(stdout)
      }
    }
    video.finish()
    try link.text("END")
  }
}
