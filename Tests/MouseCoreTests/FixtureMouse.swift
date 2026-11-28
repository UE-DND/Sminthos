import XCTest

@testable import MouseCore

final class FixtureMouse: MouseTransport {
  let model: MouseModel
  var pages: [Int: [UInt8]] = [:]
  var reports: [[UInt8]] = []
  var onWrite: (([UInt8], FixtureMouse) throws -> [UInt8])?

  init(_ model: MouseModel) {
    self.model = model
    page(0, values: [11: 0, 12: 2, 19: 4])
    page(7, values: [5: 84, 6: 3, 7: 20, 10: 1])
    page(4, values: [5: 7, 7: 15, 9: 31, 11: 63, 13: 3, 15: 2, 17: 1, 19: 0xFB, 20: 0xFF])
    page(4, 2, values: [5: 7, 7: 7, 9: 15, 11: 15, 13: 31, 15: 31, 17: 63, 19: 63])
    page(4, 3, values: [5: 255, 8: 16, 9: 32, 10: 48, 16: 255])
    page(3, values: [5: 1, 6: 4, 7: 128, 8: 64, 9: 32])
    page(6, values: [8: 1])
    page(
      5,
      values: [
        5: 0xF0, 6: 1, 7: 0xF1, 8: 1, 9: 0xF2, 10: 1,
        11: 0xFF, 12: 1, 13: 0xE5, 14: 1, 15: 0xE6, 16: 1, 17: 0xE8, 18: 1, 19: 0xE9, 20: 1,
      ])
  }

  func page(_ command: Int, _ group: Int = 0, values: [Int: UInt8]) {
    var bytes = [UInt8](repeating: 0, count: model.packetSize)
    bytes[0] = model.reportID
    bytes[1] = 0x12
    bytes[2] = UInt8(command)
    bytes[3] = UInt8(group)
    for (offset, value) in values { bytes[offset] = value }
    pages[command * 256 + group] = bytes
  }

  func exchange(_ report: [UInt8], matching prefixLength: Int) throws -> [UInt8] {
    reports.append(report)
    XCTAssertEqual(report.count, model.packetSize)
    XCTAssertEqual(report[0], model.reportID)
    if report[1] == 0x12 {
      return pages[Int(report[2]) * 256 + Int(report[3])] ?? [model.reportID, 0xFF, 0xAA]
    }
    if let onWrite { return try onWrite(report, self) }
    return report
  }

  var writes: [[UInt8]] { reports.filter { $0[1] != 0x12 } }
}
