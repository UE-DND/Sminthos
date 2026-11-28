import Foundation
import MouseCore
import MouseHID

private func probeText(_ key: StaticString, defaultValue: String.LocalizationValue) -> String {
  SminthosLocalization.string(
    .init(key, defaultValue: defaultValue, bundle: .atURL(SminthosLocalization.coreBundleURL)))
}

// Uses exactly the same device selection, transport and decoder as the macOS app.
let discovery = MouseHardware.discover()
if discovery.mice.isEmpty {
  print(probeText("probe.noDevices", defaultValue: "No configurable ASUS USB mice found."))
}
for message in discovery.messages { print(message) }
for mouse in discovery.mice {
  print(
    String(
      format: "%@  USB %04X:%04X  HID report %02X", mouse.model.name, MouseCatalog.vendorID,
      mouse.model.productID, mouse.model.reportID))
  do {
    let reading = try MouseHardware.read(mouse)
    let state = reading.state
    if let profile = state.profile {
      let profileNumber = profile + 1
      print(probeText("probe.profile", defaultValue: "Onboard Profile \(profileNumber)"))
    }
    if let battery = state.battery {
      print(probeText("probe.battery", defaultValue: "Battery \(battery)%"))
    }
    if let rate = state.pollingRate {
      print(probeText("probe.pollingRate", defaultValue: "Polling Rate \(rate) Hz"))
    }
    for (stage, value) in state.dpi.sorted(by: { $0.key < $1.key }) {
      print("DPI \(stage) = \(value)")
    }
    for slot in mouse.model.buttonSlots {
      if let code = state.bindings[slot.id] {
        print(String(format: "%@ = 0x%04X", slot.name, code))
      }
    }
    for warning in state.warnings { print(warning) }
  } catch { print(error.localizedDescription) }
}
