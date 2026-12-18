import AVFoundation
import Foundation
import ScreenCaptureKit
import VideoToolbox

func check(_ status: OSStatus) throws {
  if status != 0 { throw Failure("Erreur multimédia \(status)") }
}
func annex(_ sample: CMSampleBuffer) throws -> Data {
  guard let f = sample.formatDescription, let b = sample.dataBuffer else {
    throw Failure("Trame H.264 absente")
  }
  var d = Data()
  let start: [UInt8] = [0, 0, 0, 1]
  let att =
    CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]]
  if att?.first?[kCMSampleAttachmentKey_NotSync as String] as? Bool != true {
    for i in 0...1 {
      var ptr: UnsafePointer<UInt8>?
      var size = 0
      try check(
        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
          f, parameterSetIndex: i, parameterSetPointerOut: &ptr, parameterSetSizeOut: &size,
          parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil))
      d.append(contentsOf: start)
      d.append(ptr!, count: size)
    }
  }
  var i = 0
  while i + 4 <= b.dataLength {
    var len: UInt32 = 0
    try check(CMBlockBufferCopyDataBytes(b, atOffset: i, dataLength: 4, destination: &len))
    let n = Int(len.bigEndian)
    i += 4
    guard n > 0, i + n <= b.dataLength else { throw Failure("NAL invalide") }
    d.append(contentsOf: start)
    let off = d.count
    d.count += n
    try check(
      d.withUnsafeMutableBytes {
        CMBlockBufferCopyDataBytes(
          b, atOffset: i, dataLength: n, destination: $0.baseAddress! + off)
      })
    i += n
  }
  return d
}
final class Video {
  var session: VTCompressionSession!
  let link: Link
  let slots = DispatchSemaphore(value: 3)
  let fps: Int
  init(_ link: Link, _ w: Int, _ h: Int, _ fps: Int, _ rate: Int) throws {
    self.link = link
    self.fps = fps
    var s: VTCompressionSession?
    let spec =
      [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true] as CFDictionary
    try check(
      VTCompressionSessionCreate(
        allocator: nil, width: Int32(w), height: Int32(h), codecType: kCMVideoCodecType_H264,
        encoderSpecification: spec, imageBufferAttributes: nil, compressedDataAllocator: nil,
        outputCallback: nil, refcon: nil, compressionSessionOut: &s))
    session = s
    try check(
      VTSessionSetProperties(
        session,
        propertyDictionary: [
          kVTCompressionPropertyKey_RealTime: true,
          kVTCompressionPropertyKey_AllowFrameReordering: false,
          kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_Main_AutoLevel,
          kVTCompressionPropertyKey_ExpectedFrameRate: fps,
          kVTCompressionPropertyKey_MaxKeyFrameInterval: fps,
          kVTCompressionPropertyKey_AverageBitRate: rate,
        ] as CFDictionary))
    try check(VTCompressionSessionPrepareToEncodeFrames(session))
  }
  func push(_ image: CVPixelBuffer, _ pts: CMTime) throws {
    guard slots.wait(timeout: .now()) == .success else { return }
    let result = VTCompressionSessionEncodeFrame(
      session, imageBuffer: image, presentationTimeStamp: pts,
      duration: CMTime(value: 1, timescale: Int32(fps)), frameProperties: nil, infoFlagsOut: nil
    ) { [slots, link] status, _, sample in
      defer { slots.signal() }
      guard status == 0, let sample else {
        if status != 0 { link.stop() }
        return
      }
      do {
        try link.write(1, UInt64(max(0, sample.presentationTimeStamp.seconds * 1e6)), annex(sample))
      } catch { link.stop() }
    }
    if result != 0 {
      slots.signal()
      try check(result)
    }
  }
  func finish() {
    VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
  }
  deinit { if let session { VTCompressionSessionInvalidate(session) } }
}
