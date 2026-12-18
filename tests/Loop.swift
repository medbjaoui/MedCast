import AVFoundation
import CryptoKit
import Foundation
import VideoToolbox

final class Decoder {
  var session: VTDecompressionSession?
  var format: CMVideoFormatDescription?
  var count = 0
  func decode(_ data: Data) throws {
    let start = Data([0, 0, 0, 1])
    var pos = 0
    var nals = [Data]()
    var block = Data()
    while pos < data.count {
      let a = pos + 4
      let b = data.range(of: start, in: a..<data.count)?.lowerBound ?? data.count
      let nal = data.subdata(in: a..<b)
      if [7, 8].contains(nal[0] & 31) {
        nals.append(nal)
      } else {
        withUnsafeBytes(of: UInt32(nal.count).bigEndian) { block.append(contentsOf: $0) }
        block.append(nal)
      }
      pos = b
    }
    if session == nil {
      precondition(nals.count == 2)
      try nals[0].withUnsafeBytes { (p: UnsafeRawBufferPointer) in
        try nals[1].withUnsafeBytes { (q: UnsafeRawBufferPointer) in
          try check(
            CMVideoFormatDescriptionCreateFromH264ParameterSets(
              allocator: nil, parameterSetCount: 2,
              parameterSetPointers: [
                p.bindMemory(to: UInt8.self).baseAddress!,
                q.bindMemory(to: UInt8.self).baseAddress!,
              ], parameterSetSizes: [p.count, q.count], nalUnitHeaderLength: 4,
              formatDescriptionOut: &format))
        }
      }
      try check(
        VTDecompressionSessionCreate(
          allocator: nil, formatDescription: format!, decoderSpecification: nil,
          imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &session))
    }
    var bb: CMBlockBuffer?
    var sb: CMSampleBuffer?
    try check(
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: block.count, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: block.count, flags: 0,
        blockBufferOut: &bb))
    try check(
      block.withUnsafeBytes {
        CMBlockBufferReplaceDataBytes(
          with: $0.baseAddress!, blockBuffer: bb!, offsetIntoDestination: 0, dataLength: block.count
        )
      })
    try check(
      CMSampleBufferCreateReady(
        allocator: nil, dataBuffer: bb, formatDescription: format, sampleCount: 1,
        sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
        sampleSizeArray: [block.count], sampleBufferOut: &sb))
    try check(
      VTDecompressionSessionDecodeFrame(session!, sampleBuffer: sb!, flags: [], infoFlagsOut: nil) {
        status, _, image, _, _ in
        if status == 0, let image, CVPixelBufferGetWidth(image) == 1280,
          CVPixelBufferGetHeight(image) == 720
        {
          self.count += 1
        }
      })
  }
}
@main struct Loop {
  static func main() throws {
    var quality = Quality(1)
    precondition(!quality.update(20, 0, 0))
    for _ in 0..<6 { _ = quality.update(180, 3, 120) }
    precondition(quality.bits == 1_500_000 && quality.height == 720)
    for _ in 0..<2 { _ = quality.update(180, 3, 120) }
    precondition(quality.height == 540)
    let packet = try Link.packet(1, 42, Data([8, 9]))
    precondition(Array(packet) == [1, 0, 0, 0, 0, 0, 0, 0, 42, 0, 0, 0, 2, 8, 9])
    precondition(
      proof("0123", "test") == "3E9051218CE4494330FEBB80101520D927F628DF1DE79994A60131843BD3DFB9")
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(fd) }
    var addr = try address("127.0.0.1", 0)
    guard withAddress(&addr, { bind(fd, $0, $1) }) == 0, listen(fd, 1) == 0 else {
      throw Failure("bind")
    }
    var len: socklen_t = 16
    _ = withUnsafeMutablePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
    }
    let tx = try Link(ip: "127.0.0.1", port: addr.sin_port.bigEndian)
    let rx = Link(accept(fd, nil, nil))
    let audio = Sound(tx)
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    for i in 0..<30 {
      let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 480)!
      pcm.frameLength = 480
      for j in 0..<480 {
        for ch in 0...1 { pcm.floatChannelData![ch][j] = sin(Float(i * 480 + j) * 0.0576) * 0.3 }
      }
      try audio.encode(pcm, Double(i) / 100)
    }
    try tx.text("END")
    var packets = 0
    while true {
      let (type, time, d) = try rx.frame()
      if type == 0 { break }
      precondition(type == 2 && !d.isEmpty && abs(Int(time) - packets * 1_024_000 / 48) <= 1)
      packets += 1
    }
    print("AAC", packets)
    precondition(packets >= 10)
    let v = try Video(tx, 1280, 720, 30, 4_000_000)
    let decoder = Decoder()
    for i in 0..<35 {
      var img: CVPixelBuffer?
      try check(
        CVPixelBufferCreate(
          nil, 1280, 720, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
          [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary, &img))
      CVPixelBufferLockBaseAddress(img!, [])
      for plane in 0...1 {
        memset(
          CVPixelBufferGetBaseAddressOfPlane(img!, plane)!, plane == 0 ? Int32(20 + i * 5) : 128,
          CVPixelBufferGetBytesPerRowOfPlane(img!, plane)
            * CVPixelBufferGetHeightOfPlane(img!, plane))
      }
      CVPixelBufferUnlockBaseAddress(img!, [])
      try v.push(img!, CMTime(value: Int64(i), timescale: 30))
      v.finish()
      let (type, pts, d) = try rx.frame()
      precondition(type == 1 && abs(Int(pts) - i * 1_000_000 / 30) <= 1)
      try decoder.decode(d)
    }
    VTDecompressionSessionWaitForAsynchronousFrames(decoder.session!)
    precondition(decoder.count == 35)
    print("TCP H264 35/35 OK")
  }
}
