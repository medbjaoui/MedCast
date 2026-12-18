import AVFoundation

final class Sound {
  let link: Link
  var converter: AVAudioConverter?
  var next: Double?
  init(_ link: Link) { self.link = link }
  func push(_ sample: CMSampleBuffer) throws {
    guard let fmt = sample.formatDescription,
      let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt),
      let input = AVAudioFormat(streamDescription: asbd),
      let pcm = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: UInt32(sample.numSamples))
    else { throw Failure("Format audio absent") }
    pcm.frameLength = pcm.frameCapacity
    try check(
      CMSampleBufferCopyPCMDataIntoAudioBufferList(
        sample, at: 0, frameCount: Int32(sample.numSamples), into: pcm.mutableAudioBufferList))
    try encode(pcm, sample.presentationTimeStamp.seconds)
  }
  func encode(_ pcm: AVAudioPCMBuffer, _ pts: Double) throws {
    if converter == nil || abs((next ?? pts) - pts) > 0.2 {
      guard
        let fmt = AVAudioFormat(settings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
          AVEncoderBitRateKey: 128000,
        ]),
        let c = AVAudioConverter(from: pcm.format, to: fmt)
      else { throw Failure("AAC indisponible") }
      c.bitRate = 128000
      c.primeMethod = .none
      converter = c
      next = pts
    }
    let c = converter!
    var used = false
    while true {
      let out = AVAudioCompressedBuffer(
        format: c.outputFormat, packetCapacity: 1,
        maximumPacketSize: max(c.maximumOutputPacketSize, 4096))
      var error: NSError?
      let result = c.convert(to: out, error: &error) { _, status in
        if used {
          status.pointee = .noDataNow
          return nil
        }
        used = true
        status.pointee = .haveData
        return pcm
      }
      if let error { throw error }
      if out.byteLength > 0 {
        try link.write(2, UInt64(next! * 1e6), Data(bytes: out.data, count: Int(out.byteLength)))
        next! += 1024.0 / 48000
      }
      if result != .haveData || out.byteLength == 0 { return }
    }
  }
}
