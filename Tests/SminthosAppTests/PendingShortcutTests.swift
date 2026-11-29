import MouseCore
import Testing

@testable import Sminthos

extension ShortcutTests {
  @Test func replacementKeepsPendingOnRejectionAndClearsItAfterVerification() async throws {
    try await withController { controller, worker, system, slot, _ in
      let original = try #require(controller.shortcutTarget(for: slot, shift: false))
      await worker.next(.uncertain)
      await #expect(throws: MouseProtocolError.writeUncertain("Timeout")) {
        try await controller.saveShortcut(.preset(.copy), target: original)
      }
      let record = try #require(controller.shortcutRecord(for: slot.id, shift: false))
      let pending = try #require(record.pending)
      let current = try #require(controller.shortcutTarget(for: slot, shift: false))
      #expect(current.expectedCode == pending.code)

      await #expect(throws: ShortcutIssue.pending) {
        try await controller.saveShortcut(.preset(.paste), target: current)
      }
      #expect(await worker.applied.count == 1)

      await worker.next(.reject)
      await #expect(throws: MouseProtocolError.rejected) {
        try await controller.replaceShortcut(record, with: slot.sourceCode, target: current)
      }
      #expect(controller.shortcutRecord(for: slot.id, shift: false)?.pending == pending)

      try await controller.replaceShortcut(record, with: slot.sourceCode, target: current)
      #expect(
        await worker.applied.last
          == .guardedBinding(slot: slot.id, action: slot.sourceCode, shift: false))
      #expect(controller.state?.bindings[slot.id] == slot.sourceCode)
      #expect(controller.shortcutRecord(for: slot.id, shift: false) == nil)
      #expect(system.registered.isEmpty)
    }
  }

  @Test func clearingPendingWithoutWritingRechecksTheOrdinaryBinding() async throws {
    try await withController { controller, worker, _, slot, _ in
      let original = try #require(controller.shortcutTarget(for: slot, shift: false))
      let ordinary = try #require(original.expectedCode)
      await worker.next(.uncertainBeforeCommit)
      await #expect(throws: MouseProtocolError.writeUncertain("Timeout")) {
        try await controller.saveShortcut(.preset(.copy), target: original)
      }
      let current = try #require(controller.shortcutTarget(for: slot, shift: false))
      #expect(current.expectedCode == ordinary)
      let record = try #require(controller.shortcutRecord(for: slot.id, shift: false))

      await worker.assignOrdinary(0x01F1, slot: slot.id)
      await #expect(throws: ShortcutIssue.stale) {
        try await controller.replaceShortcut(record, with: ordinary, target: current)
      }
      #expect(controller.shortcutRecord(for: slot.id, shift: false)?.pending != nil)
      #expect(await worker.applied.count == 1)

      await worker.assignOrdinary(ordinary, slot: slot.id)
      controller.refresh()
      try await waitUntil { !controller.isBusy && controller.state?.bindings[slot.id] == ordinary }
      let refreshed = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.replaceShortcut(record, with: ordinary, target: refreshed)
      #expect(controller.shortcutRecord(for: slot.id, shift: false) == nil)
      #expect(await worker.applied.count == 1)
    }
  }

  @Test func speedShiftRecoveryRejectsAChangedStandardBinding() async throws {
    try await withController(productID: 0x1AD0) { controller, worker, _, slot, _ in
      let target = try #require(controller.shortcutTarget(for: slot, shift: true))
      await worker.next(.uncertainBeforeCommit)
      await #expect(throws: MouseProtocolError.writeUncertain("Timeout")) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      let current = try #require(controller.shortcutTarget(for: slot, shift: true))
      let record = try #require(controller.shortcutRecord(for: slot.id, shift: true))
      await worker.assignOrdinary(0x01F1, slot: slot.id)
      controller.refresh()
      try await waitUntil { !controller.isBusy && controller.state?.bindings[slot.id] == 0x01F1 }

      await #expect(throws: ShortcutIssue.stale) {
        try await controller.replaceShortcut(record, with: slot.sourceCode, target: current)
      }
      #expect(controller.shortcutRecord(for: slot.id, shift: true)?.pending != nil)
      #expect(await worker.applied.count == 1)

      let refreshed = try #require(controller.shortcutTarget(for: slot, shift: true))
      try await controller.replaceShortcut(record, with: slot.sourceCode, target: refreshed)
      #expect(
        await worker.applied.last
          == .guardedBinding(slot: slot.id, action: slot.sourceCode, shift: true))
      #expect(controller.state?.shiftBindings[slot.id] == slot.sourceCode)
      #expect(controller.shortcutRecord(for: slot.id, shift: true) == nil)
    }
  }

  @Test func adoptingAnExternallyChangedBindingRechecksItBeforeRemovingTheShortcut() async throws {
    try await withController { controller, worker, system, slot, _ in
      let target = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.saveShortcut(.preset(.copy), target: target)
      let record = try #require(controller.shortcutRecord(for: slot.id, shift: false))
      let confirmed = try #require(record.confirmed)
      let ordinary = slot.sourceCode
      await worker.assignOrdinary(ordinary, slot: slot.id)
      controller.refresh()
      try await waitUntil { !controller.isBusy && controller.state?.bindings[slot.id] == ordinary }
      let current = try #require(controller.shortcutTarget(for: slot, shift: false))
      #expect(controller.shortcuts.issue(at: record.address) == .pending)
      #expect(system.registered.isEmpty)

      await worker.assignOrdinary(confirmed.code, slot: slot.id)
      await #expect(throws: ShortcutIssue.stale) {
        try await controller.replaceShortcut(record, with: ordinary, target: current)
      }
      #expect(controller.shortcutRecord(for: slot.id, shift: false) == record)
      #expect(await worker.applied.count == 1)

      await worker.assignOrdinary(ordinary, slot: slot.id)
      controller.refresh()
      try await waitUntil { !controller.isBusy && controller.state?.bindings[slot.id] == ordinary }
      let refreshed = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.replaceShortcut(record, with: ordinary, target: refreshed)
      #expect(controller.shortcutRecord(for: slot.id, shift: false) == nil)
      #expect(!controller.shortcuts.reserves(confirmed.code))
      await #expect(throws: ShortcutIssue.stale) {
        try await controller.replaceShortcut(record, with: 0x01F1, target: refreshed)
      }
      #expect(await worker.applied.count == 1)
    }
  }

  @Test func ordinaryGuardedEditRespectsTriggerReservationsAndRemovesTheShortcut() async throws {
    try await withController { controller, worker, _, slot, _ in
      let target = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.saveShortcut(.preset(.copy), target: target)
      let record = try #require(controller.shortcutRecord(for: slot.id, shift: false))
      let confirmed = try #require(record.confirmed)
      let current = try #require(controller.shortcutTarget(for: slot, shift: false))

      controller.apply(.guardedBinding(slot: slot.id, action: confirmed.code, shift: false))
      #expect(controller.alertError == ShortcutIssue.conflict.text(using: controller.l10n))
      controller.alertError = nil
      controller.apply(.shortcutTrigger(slot: slot.id, code: confirmed.code, shift: false))
      #expect(controller.alertError == ShortcutIssue.conflict.text(using: controller.l10n))
      #expect(await worker.applied.count == 1)

      try await controller.replaceShortcut(record, with: slot.sourceCode, target: current)
      #expect(
        await worker.applied.last
          == .guardedBinding(slot: slot.id, action: slot.sourceCode, shift: false))
      #expect(controller.state?.bindings[slot.id] == slot.sourceCode)
      #expect(controller.shortcutRecord(for: slot.id, shift: false) == nil)
    }
  }
}
