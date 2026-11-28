import Foundation
import MouseCore

enum HIDLocalization {
  static func string(
    _ key: StaticString, defaultValue: String.LocalizationValue
  ) -> String {
    SminthosLocalization.string(
      .init(key, defaultValue: defaultValue, bundle: .atURL(Bundle.module.bundleURL)))
  }
}
