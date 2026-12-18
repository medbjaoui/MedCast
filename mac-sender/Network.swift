import CryptoKit
import Foundation

func discover() -> [String: String] {
  let fd = socket(AF_INET, SOCK_DGRAM, 0)
  guard fd >= 0 else { return [:] }
  defer { close(fd) }
  var on: Int32 = 1
  var t = timeval(tv_sec: 1, tv_usec: 0)
  setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, 4)
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, 16)
  var a = sockaddr_in()
  a.sin_len = 16
  a.sin_family = UInt8(AF_INET)
  a.sin_port = UInt16(47770).bigEndian
  a.sin_addr.s_addr = INADDR_BROADCAST
  _ = withAddress(&a) { sendto(fd, "MEDCAST1", 8, 0, $0, $1) }
  var result = [String: String]()
  let until = Date().addingTimeInterval(2)
  while Date() < until {
    var buf = [UInt8](repeating: 0, count: 180)
    var len: socklen_t = 16
    let n = withUnsafeMutablePointer(to: &a) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buf, 180, 0, $0, &len) }
    }
    if n <= 0 { break }
    let name = String(decoding: buf.prefix(n), as: UTF8.self)
    let ip = String(cString: inet_ntoa(a.sin_addr))
    if name.hasPrefix("MEDCAST1 "), (try? address(ip)) != nil {
      result[ip] = String(name.dropFirst(9))
    }
  }
  return result
}
func pair(_ link: Link, pin: () throws -> String) throws {
  let defaults = UserDefaults.standard
  let id = defaults.string(forKey: "macID") ?? UUID().uuidString
  defaults.set(id, forKey: "macID")
  let key = P256.KeyAgreement.PrivateKey()
  let pub = key.publicKey.x963Representation.base64EncodedString()
  try link.text("MC1 " + id + " " + pub)
  let fields = try link.message().components(separatedBy: " ")
  guard fields.count == 3, let bytes = Data(base64Encoded: fields[2]) else {
    throw Failure("Réponse TV invalide")
  }
  let peer = try P256.KeyAgreement.PublicKey(x963Representation: bytes)
  let shared = try key.sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes {
    Data($0).base64EncodedString()
  }
  let store = "tv." + fields[1]
  let secret = fields[0] == "PIN" ? try pin() : defaults.string(forKey: store) ?? ""
  guard !secret.isEmpty else { throw Failure("Effacez les jumelages sur la TV") }
  let context = shared + id + fields[1]
  try link.text(proof(secret, "Mac" + context))
  guard try link.message() == proof(secret, "TV" + context) else {
    throw Failure("Jumelage refusé")
  }
  if fields[0] == "PIN" { defaults.set(proof(secret, "Trust" + context), forKey: store) }
}
