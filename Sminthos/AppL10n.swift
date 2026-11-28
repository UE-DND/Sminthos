import Foundation
import MouseCore
import SwiftUI

struct AppL10n: Equatable, Sendable {
  let language: AppLanguage

  var locale: Locale { language.locale }

  func tr(_ resource: LocalizedStringResource) -> String {
    SminthosLocalization.string(resource, language: language)
  }
}

extension EnvironmentValues {
  @Entry var l10n = AppL10n(language: .system)
}
