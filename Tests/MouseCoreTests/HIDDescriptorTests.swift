import Foundation
import XCTest

@testable import MouseHID

final class HIDDescriptorTests: XCTestCase {
  // The three application collections share a single IOHIDDevice on the Keris II Ace OMNI receiver.
  private func omniCollection(id: UInt8, page: UInt8) -> [UInt8] {
    [
      0x06, page, 0xff, 0x09, 1, 0xa1, 1, 0x85, id, 0x09, 2, 0x75, 8, 0x95, 63,
      0x15, 0, 0x26, 0xff, 0, 0x81, 2, 0x09, 3, 0x75, 8, 0x95, 63, 0x91, 2, 0xc0,
    ]
  }

  func testOmniCollectionsAndExactReportDirections() throws {
    let bytes =
      omniCollection(id: 1, page: 2) + omniCollection(id: 2, page: 0)
      + omniCollection(id: 3, page: 1)
    let descriptor = try XCTUnwrap(ReportDescriptor(Data(bytes)))
    XCTAssertTrue(descriptor.supports(1, size: 64, page: 0xff02))
    XCTAssertTrue(descriptor.supports(3, size: 64, page: 0xff01))
    XCTAssertFalse(descriptor.supports(2, size: 64, page: 0xff01))
    XCTAssertFalse(descriptor.supports(3, size: 65, page: 0xff01))
    XCTAssertFalse(descriptor.supports(0, size: 64))
  }

  func testUnnumberedReportUsesVirtualLeadingZero() throws {
    let data: [UInt8] = [6, 0, 0xff, 9, 1, 0xa1, 1, 0x75, 8, 0x95, 64, 0x81, 2, 0x91, 2, 0xc0]
    let descriptor = try XCTUnwrap(ReportDescriptor(Data(data)))
    XCTAssertTrue(descriptor.supports(0, size: 65))
    XCTAssertFalse(descriptor.supports(0, size: 66))
    var unrelated = data
    unrelated[2] = 0
    XCTAssertFalse(try XCTUnwrap(ReportDescriptor(Data(unrelated))).supports(0, size: 65))
    XCTAssertNil(ReportDescriptor(Data(data.dropLast())))
    XCTAssertNil(ReportDescriptor(Data([6, 1])))
  }
}
