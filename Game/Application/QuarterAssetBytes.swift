import Darwin
import Foundation

func readExactDistrictBytes(from url: URL, expected: Int) throws -> Data? {
  guard expected >= 0, expected < Int.max else { return nil }
  let descriptor = url.path.withCString { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
  guard descriptor >= 0 else { return nil }
  let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  defer { try? file.close() }
  var info = stat()
  guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
        info.st_size == expected else { return nil }
  var data = Data()
  data.reserveCapacity(expected)
  while data.count <= expected {
    guard let part = try file.read(upToCount: expected + 1 - data.count), !part.isEmpty else { break }
    data.append(part)
  }
  return data.count == expected ? data : nil
}
