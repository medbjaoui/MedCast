import AppKit
import CoreAudio

// Hold the mute only while the TV owns playback. Never change the volume level.
final class Output {
  private var device: AudioDeviceID = 0
  private var changed = false
  private var observer: NSObjectProtocol?
  private var mute = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyMute,
    mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
  private func current() throws -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id: UInt32 = 0
    var size: UInt32 = 4
    try check(
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id))
    return id
  }
  private func muted() throws -> Bool {
    var value: UInt32 = 0
    var size: UInt32 = 4
    try check(AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &value))
    return value != 0
  }
  func silence() throws {
    device = try current()
    guard AudioObjectHasProperty(device, &mute) else {
      throw Failure("Cette sortie ne permet pas la coupure locale. Sélectionnez Mac uniquement.")
    }
    if try !muted() {
      var value: UInt32 = 1
      try check(AudioObjectSetPropertyData(device, &mute, 0, nil, 4, &value))
      changed = true
      observer = NotificationCenter.default.addObserver(
        forName: NSApplication.willTerminateNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.restore() }
    }
    try verify()
  }
  func verify() throws {
    guard try current() == device, try muted() else {
      throw Failure("La sortie audio locale a changé. Partage arrêté.")
    }
  }
  func restore() {
    if let observer {
      NotificationCenter.default.removeObserver(observer)
      self.observer = nil
    }
    if changed {
      var value: UInt32 = 0
      if AudioObjectSetPropertyData(device, &mute, 0, nil, 4, &value) == noErr { changed = false }
    }
  }
  deinit { restore() }
}
