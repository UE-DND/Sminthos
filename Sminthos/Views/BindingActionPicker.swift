import SwiftUI

enum BindingPickerChoice: Hashable {
  case ordinary(UInt16)
  case shortcutPreset(ShortcutPreset)
  case recordShortcut
  case reapplyShortcut
}

struct BindingActionPicker: View {
  struct Option: Identifiable {
    let id: BindingPickerChoice
    let title: String
    let isCurrent: Bool
    let isAvailable: Bool
  }

  struct Group: Identifiable {
    let id: String
    let title: String
    var options: [Option]
  }

  let title: String
  let currentAction: String
  let groups: [Group]
  let choose: (BindingPickerChoice) -> Void

  @Environment(\.l10n) private var l10n
  @State private var query = ""
  @State private var selection: BindingPickerChoice?
  @FocusState private var searchFocused: Bool

  private var matchingGroups: [Group] {
    let pattern = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return groups.compactMap { group in
      var matches = group
      if !pattern.isEmpty {
        matches.options = group.options.filter { $0.title.localizedStandardContains(pattern) }
      }
      return matches.options.isEmpty ? nil : matches
    }
  }

  var body: some View {
    let matches = matchingGroups
    let options = matches.flatMap(\.options)
    let selected = options.first { $0.id == selection }
    let searchLabel = l10n.tr(.init("bindings.picker.search", defaultValue: "Search actions"))

    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(
          l10n.tr(
            .init("bindings.picker.current", defaultValue: "Current action · \(currentAction)"))
        )
        .font(.callout)
        .foregroundStyle(.secondary)
      }

      TextField(searchLabel, text: $query)
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.leading)
        .focused($searchFocused)
        .onKeyPress(.downArrow) { moveSelection(by: 1, in: options) }
        .onKeyPress(.upArrow) { moveSelection(by: -1, in: options) }
        .onSubmit { submit(selected) }

      if matches.isEmpty {
        ContentUnavailableView(
          l10n.tr(.init("bindings.picker.empty", defaultValue: "No Matching Actions")),
          systemImage: "magnifyingglass"
        )
        .frame(maxHeight: .infinity)
      } else {
        ScrollViewReader { reader in
          List(selection: $selection) {
            ForEach(matches) { group in
              Section(group.title) {
                ForEach(group.options) { option in
                  optionRow(option)
                    .tag(option.id)
                    .id(option.id)
                }
              }
            }
          }
          .listStyle(.inset)
          .onKeyPress(.return) {
            submit(selected)
            return .handled
          }
          .onChange(of: selection, initial: true) { _, item in
            if let item { reader.scrollTo(item) }
          }
        }
      }

      HStack {
        Spacer()
        Button(l10n.tr(.init("bindings.picker.choose", defaultValue: "Choose"))) {
          submit(selected)
        }
        .keyboardShortcut(.defaultAction)
        .disabled(selected?.isAvailable != true)
      }
    }
    .padding(14)
    .frame(width: 354, height: 365)
    .onAppear {
      selection = options.first(where: \.isCurrent)?.id ?? options.first?.id
      searchFocused = true
    }
    .onChange(of: query) { _, _ in selection = options.first?.id }
  }

  private func optionRow(_ option: Option) -> some View {
    HStack {
      Text(option.title)
        .foregroundStyle(option.isAvailable ? .primary : .secondary)
      Spacer()
      if option.isCurrent {
        Image(systemName: "checkmark").accessibilityHidden(true)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture(count: 2) { submit(option) }
  }

  private func moveSelection(by offset: Int, in options: [Option]) -> KeyPress.Result {
    guard !options.isEmpty else { return .ignored }
    if let current = options.firstIndex(where: { $0.id == selection }) {
      let next = min(options.count - 1, max(0, current + offset))
      selection = options[next].id
    } else {
      selection = options.first?.id
    }
    return .handled
  }

  private func submit(_ option: Option?) {
    guard let option, option.isAvailable else { return }
    choose(option.id)
  }
}
