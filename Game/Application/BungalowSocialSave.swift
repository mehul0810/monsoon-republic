import Darwin
import Foundation

struct BungalowSocialSave {
  struct Snapshot: Codable {
    let version: Int
    let history: BungalowSocialHistory
  }

  enum Problem: Error { case invalid, changed, unavailable }
  static let byteLimit = 8_192
  let url: URL

  static var playerFile: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("Monsoon Republic", isDirectory: true)
      .appendingPathComponent("bungalow-relationships.json")
  }

  func load() throws -> BungalowSocialHistory {
    let descriptor = url.path.withCString { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
    if descriptor < 0 {
      if errno == ENOENT { return BungalowSocialHistory() }
      throw Problem.unavailable
    }
    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? file.close() }
    var info = stat()
    guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
          info.st_size > 0, info.st_size <= Self.byteLimit else { throw Problem.invalid }
    var data = Data()
    while data.count <= Self.byteLimit,
          let part = try file.read(upToCount: Self.byteLimit + 1 - data.count), !part.isEmpty {
      data.append(part)
    }
    guard data.count <= Self.byteLimit,
          let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
          snapshot.version == 1, snapshot.history.isValid else { throw Problem.invalid }
    return snapshot.history
  }

  /// Serialize updates from two game windows or processes. Compare the expected
  /// history while holding the lock so a stale session cannot overwrite a save.
  func write(_ history: BungalowSocialHistory, replacing original: BungalowSocialHistory) throws {
    guard history.isValid else { throw Problem.invalid }
    let directory = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    let lockURL = url.appendingPathExtension("lock")
    let descriptor = lockURL.path.withCString { open($0, O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600) }
    guard descriptor >= 0 else { throw Problem.unavailable }
    defer { close(descriptor) }
    var info = stat()
    guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
          flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw Problem.unavailable }
    guard try load() == original else { throw Problem.changed }
    let data = try JSONEncoder().encode(Snapshot(version: 1, history: history))
    guard data.count <= Self.byteLimit else { throw Problem.invalid }
    try data.write(to: url, options: .atomic)
  }
}
