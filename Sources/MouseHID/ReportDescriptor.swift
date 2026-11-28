import Foundation

/// HID report lengths exclude the virtual leading zero that HidSharp uses for unnumbered reports.
struct ReportDescriptor {
  struct Fields {
    var bits = 0
    var pages = Set<Int>()
    var byteCount: Int { (bits + 7) / 8 }
  }

  private struct Globals {
    var usagePage = 0
    var size = 0
    var count = 0
    var report = 0
  }

  private(set) var inputs: [Int: Fields] = [:]
  private(set) var outputs: [Int: Fields] = [:]

  init?(_ data: Data) {
    let bytes = Array(data)
    var offset = 0
    var globals = Globals()
    var stack: [Globals] = []
    var collections: [Int] = []
    var usagePage: Int?
    while offset < bytes.count {
      let tag = Int(bytes[offset])
      offset += 1
      if tag == 0xfe {
        guard offset + 2 <= bytes.count else { return nil }
        offset += 2 + Int(bytes[offset])
        guard offset <= bytes.count else { return nil }
        continue
      }
      let length = [0, 1, 2, 4][tag & 3]
      guard offset + length <= bytes.count else { return nil }
      var value = 0
      for index in 0..<length { value |= Int(bytes[offset + index]) << (index * 8) }
      offset += length
      switch tag & 0xfc {
      case 0x04: globals.usagePage = value
      case 0x74: globals.size = value
      case 0x84: globals.report = value
      case 0x94: globals.count = value
      case 0xa4: stack.append(globals)
      case 0xb4:
        guard let previous = stack.popLast() else { return nil }
        globals = previous
      case 0x08: usagePage = length == 4 ? value >> 16 : globals.usagePage
      case 0xa0: collections.append(usagePage ?? globals.usagePage)
      case 0xc0:
        guard collections.popLast() != nil else { return nil }
      case 0x80, 0x90:
        guard globals.size <= 65536, globals.count <= 65536 else { return nil }
        let bits = globals.size * globals.count
        let page = collections.first ?? globals.usagePage
        if tag & 0xfc == 0x80 {
          inputs[globals.report, default: Fields()].bits += bits
          inputs[globals.report, default: Fields()].pages.insert(page)
        } else {
          outputs[globals.report, default: Fields()].bits += bits
          outputs[globals.report, default: Fields()].pages.insert(page)
        }
      default: break
      }
      if tag & 0x0c == 0 { usagePage = nil }
    }
    guard collections.isEmpty else { return nil }
  }

  func supports(_ report: Int, size: Int, page: Int? = nil) -> Bool {
    guard let input = inputs[report], let output = outputs[report], size > 0 else { return false }
    let pages = input.pages.intersection(output.pages)
    let vendorCollection = page.map(pages.contains) ?? pages.contains(where: { $0 >= 0xff00 })
    // A few direct variants use 64-byte HidSharp buffers on 64-byte unnumbered interfaces.
    let numberedByte = report == 0 ? 0 : 1
    return vendorCollection && input.byteCount + numberedByte >= size - (report == 0 ? 1 : 0)
      && output.byteCount + numberedByte >= size - (report == 0 ? 1 : 0)
  }
}
