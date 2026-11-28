import Foundation
import IOKit.hid
import MouseCore
import XCTest
import os

@testable import MouseHID

final class HIDLifetimeTests: XCTestCase {
  func testSubscriptionUsesTheSameContextAndBufferWhenBodyThrows() throws {
    let reports = try HIDInputReports(capacity: 64)
    var callbacks: [Bool] = []
    var contexts: [UnsafeMutableRawPointer] = []
    var buffers: [UnsafeMutablePointer<UInt8>] = []
    XCTAssertThrowsError(
      try reports.withSubscription(register: { buffer, capacity, callback, context in
        XCTAssertEqual(capacity, 64)
        callbacks.append(callback != nil)
        contexts.append(context)
        buffers.append(buffer)
      }) {
        XCTAssertEqual(callbacks, [true])
        throw MouseIOError("模拟设备断开")
      })
    XCTAssertEqual(callbacks, [true, false])
    XCTAssertEqual(contexts.first, contexts.last)
    XCTAssertEqual(buffers.first, buffers.last)
  }

  func testWaitStopsAfterTheRunLoopFinishesStopsOrTimesOut() throws {
    let previous = SminthosLocalization.language
    SminthosLocalization.language = .english
    defer { SminthosLocalization.language = previous }
    let reports = try HIDInputReports(capacity: 64)
    let request: [UInt8] = [1, 0xa0, 0]
    for outcome in [CFRunLoopRunResult.finished, .stopped, .timedOut] {
      var passes = 0
      XCTAssertThrowsError(
        try reports.waitForReply(to: request, matching: 3) { remaining in
          passes += 1
          XCTAssertGreaterThan(remaining, 0)
          XCTAssertLessThanOrEqual(remaining, 0.4)
          if outcome == .finished {
            return CFRunLoopRunInMode(
              CFRunLoopMode("Sminthos.test.empty" as CFString), remaining, true)
          }
          return outcome
        }
      ) { error in
        let text = outcome == .timedOut ? "did not respond" : "stopped receiving reports"
        XCTAssertTrue(error.localizedDescription.contains(text), error.localizedDescription)
      }
      XCTAssertEqual(passes, 1)
    }
  }

  func testWaitDeliversMatchingAndFirmwareErrorReports() throws {
    let reports = try HIDInputReports(capacity: 8)
    let request: [UInt8] = [0, 0x12, 0x4]
    var deliver: (([UInt8]) -> Void)?
    try reports.withSubscription(
      register: { buffer, _, callback, context in
        guard let callback else {
          deliver = nil
          return
        }
        deliver = { bytes in
          for (index, byte) in bytes.enumerated() { buffer[index] = byte }
          callback(context, kIOReturnSuccess, nil, kIOHIDReportTypeInput, 0, buffer, bytes.count)
        }
      },
      {
        for payload: [UInt8] in [[0x12, 0x4, 3], [0xff, 0xaa]] {
          var passes = 0
          let reply = try reports.waitForReply(to: request, matching: 3) { _ in
            passes += 1
            deliver?(passes == 1 ? [0x12, 0x9] : payload)
            return .handledSource
          }
          XCTAssertEqual(reply, [0] + payload)
          XCTAssertEqual(passes, 2)
        }
      })
    XCTAssertNil(deliver)
  }

  func testConcurrentTransactionsRunOneAtATimeOffMain() async {
    let events = OSAllocatedUnfairLock(initialState: [Int]())
    await withTaskGroup(of: Void.self) { group in
      for index in 0..<16 {
        group.addTask {
          await MouseHardwareClient.perform {
            XCTAssertFalse(Thread.isMainThread)
            events.withLock { $0.append(index) }
            Thread.sleep(forTimeInterval: 0.001)
            events.withLock { $0.append(index) }
          }
        }
      }
    }
    let completed = events.withLock { $0 }
    XCTAssertEqual(completed.count, 32)
    for index in stride(from: 0, to: completed.count, by: 2) {
      XCTAssertEqual(completed[index], completed[index + 1])
    }
  }

  private final class Observation {
    let onRelease: () -> Void
    init(onRelease: @escaping () -> Void) { self.onRelease = onRelease }
    deinit { onRelease() }
  }

  func testConnectionStreamDeliversInitialAndChangeEventsThenReleasesOnCancel() async {
    let send = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)
    let initial = XCTestExpectation(description: "initial scan after registration")
    let changed = XCTestExpectation(description: "USB change triggers a scan")
    let released = XCTestExpectation(description: "cancellation releases registry observation")
    let stream = USBConnectionEvents.stream { queue, signal in
      send.withLock { $0 = signal }
      return Observation {
        dispatchPrecondition(condition: .onQueue(queue))
        released.fulfill()
      }
    }
    let consumer = Task {
      var iterator = stream.makeAsyncIterator()
      if await iterator.next() != nil { initial.fulfill() }
      if await iterator.next() != nil { changed.fulfill() }
      while await iterator.next() != nil {}
    }
    let initialResult = await XCTWaiter.fulfillment(of: [initial], timeout: 2)
    XCTAssertEqual(initialResult, .completed)
    send.withLock { $0 }?()
    let changeResult = await XCTWaiter.fulfillment(of: [changed], timeout: 2)
    XCTAssertEqual(changeResult, .completed)
    consumer.cancel()
    let releaseResult = await XCTWaiter.fulfillment(of: [released], timeout: 2)
    XCTAssertEqual(releaseResult, .completed)
    await consumer.value
  }

  func testDroppingAnUnconsumedStreamReleasesItsObservation() async {
    let subscribed = XCTestExpectation(description: "registered")
    let released = XCTestExpectation(description: "released without iterating")
    var stream: AsyncStream<Void>? = USBConnectionEvents.stream { _, signal in
      subscribed.fulfill()
      return Observation { withExtendedLifetime(signal) { released.fulfill() } }
    }
    XCTAssertNotNil(stream)
    let subscriptionResult = await XCTWaiter.fulfillment(of: [subscribed], timeout: 2)
    XCTAssertEqual(subscriptionResult, .completed)
    stream = nil
    let releaseResult = await XCTWaiter.fulfillment(of: [released], timeout: 2)
    XCTAssertEqual(releaseResult, .completed)
  }

  func testFailedObservationStillTriggersAnInitialScanAndFinishes() async {
    let stream = USBConnectionEvents.stream { _, _ in nil }
    var iterator = stream.makeAsyncIterator()
    let initial: Void? = await iterator.next()
    XCTAssertNotNil(initial)
    let finished: Void? = await iterator.next()
    XCTAssertNil(finished)
  }
}
