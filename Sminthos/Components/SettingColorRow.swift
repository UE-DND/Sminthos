import AppKit
import MouseCore
import SwiftUI

extension MouseRGB {
  var uiColor: Color {
    Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
  }

  init?(uiColor: Color) {
    guard let components = NSColor(uiColor).usingColorSpace(.sRGB) else { return nil }
    func byte(_ channel: CGFloat) -> UInt8 { UInt8(clamping: Int((channel * 255).rounded())) }
    self.init(
      r: byte(components.redComponent), g: byte(components.greenComponent),
      b: byte(components.blueComponent))
  }

  var hexString: String {
    String(format: "#%02X%02X%02X", r, g, b)
  }
}

enum MouseColorSetting {
  case dpi(stage: Int)
  case lighting(zone: LightingZone, mode: LightingMode)

  func change(to color: MouseRGB, model: MouseModel, state: MouseState) -> MouseChange? {
    switch self {
    case .dpi(let stage):
      guard let count = state.activeDPICount(for: model), stage > 0, stage <= count,
        !model.canChangeDPIProfile || state.dpiStage == stage,
        state.standardPerformanceRestriction(for: model) == nil,
        case .success(let dpi) = state.linkedDPI(at: stage, for: model),
        let current = state.dpiColors[stage], current != color
      else { return nil }
      return .dpi(stage: stage, value: dpi, color: color)
    case .lighting(let zone, let mode):
      let sourceZone = zone == 3 ? model.lightingZones.first : zone
      guard let sourceZone, var current = state.lighting[sourceZone], current.mode == mode,
        model.supportsColor(for: mode), !(model.supportsRandomColor(for: mode) && current.random),
        current.color != color
      else { return nil }
      current.color = color
      return .lighting(zone: zone, setting: current)
    }
  }
}

enum ColorSubmission {
  case finished
  case waitingForDevice(AsyncStream<Void>)
}

struct SettingColorRow: View {
  let title: String
  let color: MouseRGB?
  let commit: (MouseRGB) -> ColorSubmission

  @State private var pending: MouseRGB?

  var body: some View {
    LabeledContent(title) {
      if let color {
        let selection = pending
        let displayed = selection ?? color
        HStack(spacing: 8) {
          Text(displayed.hexString)
            .font(.callout.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
          ColorPicker(
            title,
            selection: Binding(
              get: { displayed.uiColor },
              set: { selectedColor in
                if let picked = MouseRGB(uiColor: selectedColor) { pending = picked }
              }
            ), supportsOpacity: false
          )
          .labelsHidden()
        }
        .task(id: selection) {
          guard let selection else { return }
          await Self.submitAfterDebounce(whileCurrent: { pending == selection }) {
            commit(selection)
          }
          if !Task.isCancelled, pending == selection { pending = nil }
        }
        .onDisappear { pending = nil }
      } else {
        UnknownValueText()
      }
    }
  }

  static func submitAfterDebounce(
    delay: Duration = .milliseconds(300), whileCurrent: () -> Bool, submit: () -> ColorSubmission
  ) async {
    do { try await Task.sleep(for: delay) } catch { return }
    while !Task.isCancelled, whileCurrent() {
      switch submit() {
      case .finished: return
      case .waitingForDevice(let activityChange):
        for await _ in activityChange { break }
      }
    }
  }
}
