import CryptoKit
import Darwin
import Foundation

struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}
func proof(_ key: String, _ nonce: String) -> String {
  HMAC<SHA256>.authenticationCode(for: Data(nonce.utf8), using: SymmetricKey(data: Data(key.utf8)))
    .map { String(format: "%02X", $0) }.joined()
}
func address(_ ip: String, _ port: UInt16 = 47771) throws -> sockaddr_in {
  var a = sockaddr_in()
  a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  a.sin_family = sa_family_t(AF_INET)
  a.sin_port = port.bigEndian
  guard inet_pton(AF_INET, ip, &a.sin_addr) == 1 else { throw Failure("IP invalide") }
  let n = a.sin_addr.s_addr.bigEndian
  guard n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8 || n >> 24 == 127 else {
    throw Failure("Utilisez une adresse IPv4 privée")
  }
  return a
}
func withAddress<T>(_ a: inout sockaddr_in, _ f: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
  withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, 16) } }
}
final class Link {
  let fd: Int32
  private let lock = NSLock()
  init(_ socket: Int32) {
    fd = socket
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, 4)
    timeout(5)
    var t = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &t, 16)
  }
  func timeout(_ seconds: Int) {
    var t = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, 16)
  }
  convenience init(ip: String, port: UInt16 = 47771) throws {
    var a = try address(ip, port)
    self.init(socket(AF_INET, SOCK_STREAM, 0))
    var seconds: Int32 = 4
    setsockopt(fd, IPPROTO_TCP, TCP_CONNECTIONTIMEOUT, &seconds, 4)
    guard withAddress(&a, { connect(fd, $0, $1) }) == 0 else {
      throw Failure("Connexion impossible à " + ip)
    }
  }
  func stop() { shutdown(fd, SHUT_RDWR) }
  deinit { close(fd) }
  static func packet(_ type: UInt8, _ time: UInt64, _ data: Data) throws -> Data {
    guard data.count <= 524288 else { throw Failure("Trame trop grande") }
    var d = Data([type])
    withUnsafeBytes(of: time.bigEndian) { d.append(contentsOf: $0) }
    withUnsafeBytes(of: UInt32(data.count).bigEndian) { d.append(contentsOf: $0) }
    d.append(data)
    return d
  }
  func write(_ type: UInt8, _ time: UInt64, _ data: Data) throws {
    let d = try Link.packet(type, time, data)
    lock.lock()
    defer { lock.unlock() }
    try d.withUnsafeBytes { p in
      var i = 0
      while i < d.count {
        let n = send(fd, p.baseAddress! + i, d.count - i, 0)
        guard n > 0 else { throw Failure("Envoi interrompu") }
        i += n
      }
    }
  }
  func text(_ msg: String, _ pts: UInt64 = 0) throws { try write(0, pts, Data(msg.utf8)) }
  func read(_ n: Int) throws -> Data {
    var d = Data(count: n)
    try d.withUnsafeMutableBytes { p in
      var i = 0
      while i < n {
        let m = recv(fd, p.baseAddress! + i, n - i, 0)
        guard m > 0 else { throw Failure("TV déconnectée ou délai dépassé") }
        i += m
      }
    }
    return d
  }
  func frame() throws -> (UInt8, UInt64, Data) {
    let h = try read(13)
    let n = h[9...].reduce(0) { $0 * 256 + Int($1) }
    guard n <= 524288 else { throw Failure("Taille invalide") }
    return (h[0], h[1...8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }, try read(n))
  }
  func message() throws -> String {
    let (type, _, d) = try frame()
    guard type == 0, d.count < 4096 else { throw Failure("Commande invalide") }
    return String(decoding: d, as: UTF8.self)
  }
}
