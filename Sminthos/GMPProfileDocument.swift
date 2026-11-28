import SwiftUI
import UniformTypeIdentifiers

extension UTType {
  static let gmp1 = UTType(importedAs: "org.ghelpermouselab.gmp1", conformingTo: .data)
}

struct GMPProfileDocument: FileDocument {
  static let readableContentTypes: [UTType] = [.gmp1]
  let data: Data

  init(data: Data) {
    self.data = data
  }

  init(configuration: ReadConfiguration) throws {
    try self.init(reading: configuration.file)
  }

  init(reading file: FileWrapper) throws {
    guard file.isRegularFile, let contents = file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    data = contents
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
