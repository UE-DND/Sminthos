import Foundation

enum ProfileFileReader {
  static func read(_ url: URL) async throws -> Data {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(with: Result { try contents(of: url) })
      }
    }
  }

  private static func contents(of url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let fileURL = url.resolvingSymlinksInPath()
    guard try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let file = try FileHandle(forReadingFrom: fileURL)
    defer { try? file.close() }
    let limit = 4096
    let data = try file.read(upToCount: limit + 1) ?? Data()
    guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
    return data
  }
}
