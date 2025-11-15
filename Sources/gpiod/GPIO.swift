//
//  GPIO.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//
//  See: https://git.kernel.org/pub/scm/libs/libgpiod/libgpiod.git
//
//  For C language library documenation see libgpiod.readthedocs.io.
//
//  The GPIO namespace is at the top of hierarchy of parent and child types.
//  The type names mostly follow the convention of the C API, although line `offset` in C has been translated to `index` for Swift.
//  There are also a few pure Swift types for convenience and thread safety.
//  Note, there are three Info types, two Configuration types, two Edge types, two EventType types, and two Index types.
//
//  GPIO
//      Chip                                // a reference to a specific GPIO hardware device
//          Info                            // information about a chip
//      Context, ChipInfo, EdgeEvent, InfoEvent, LineInfo   // pure Swift types to facilitate thread safety
//      Event
//          Edge                            // an event indicating a value change on an input line, e.g. a rising or falling edge
//              Buffer                      // a memory object to read edge events into to extract for consumption
//                  Index                   // a integer convenience type indicating and event in a buffer
//              EventType                   // a pure Swift convenience type indicating the type of edge event
//          Info                            // an event indicating a change in a line's info, e.g., a line was requested or released
//              EventType                   // a pure Swift convenience type
//      Failure                             // the pure Swift type of all errors thrown by the gpiod module
//      Line                                // an I/O line on the GPIO chip designated by an index, e.g., 2-27 on many Raspberry Pis
//          Configuration, Settings         // used to set a line's configuration, e.g., input or output, etc.
//          Info                            // information about a line's configuration
//          Index                           // a integer convenience type, referred to as `offset` in the C API
//          Bias, Direction, Drive, Edge, Value   // line configuration and state types
//          Request                         // gets and sets values of a line and registers for edge events
//              Configuration               // used to set a request's configuration
//      Clock, Timeout, Timestamp, WaitResponse   // pure Swift convenience types
//

import Cgpiod

#if canImport(FoundationExtensions)
import FoundationExtensions
#else
import Foundation
#endif

public enum GPIO {

    @inlinable public static var apiVersion: String { unsafe gpiod_api_version().map { unsafe String(cString: $0) } ?? "" }

    /// A convenience type for line clock values.
    ///
    public enum Clock: UInt32, Sendable {
        case monotonic = 1, realtime, hte   // gpiod_line_clock

        /// A timestamp for this moment.
        ///
        public var timestamp: Timestamp { Timestamp(nanoseconds: sinceEpoch.nanoseconds) }
        
        /// The timespan from the clock's epoch until now.
        ///
        @inlinable public var sinceEpoch: Duration {
            var timeSpec = timespec()
            unsafe clock_gettime(clockId, &timeSpec)
            return Duration(timeSpec)
        }

        @inlinable public var clockId: clockid_t {
            switch self {
                case .monotonic: return CLOCK_MONOTONIC
                case .realtime: return CLOCK_REALTIME
                case .hte: fatalError("HTE Linux timestamps are unsupported for time calculations")   // see hte_request_ts_ns()
            }
        }

        @inlinable internal var native: gpiod_line_clock { gpiod_line_clock(self.rawValue) }

        internal init(native: gpiod_line_clock) {
            guard let value = Clock(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
            self = value
        }
    }

    /// A convenience type for all gpiod timeout values.
    ///
    public struct Timeout: Sendable {
        public let nanoseconds: Int64

        public static let immediate = Timeout(0)
        public static let infinite = Timeout(-1)

        @inlinable public static func microseconds(_ microseconds: Int64) -> Timeout { .init(microseconds*1000) }
        @inlinable public static func milliseconds(_ milliseconds: Int64) -> Timeout { .init(milliseconds*1_000_000) }
        @inlinable public static func nanoseconds(_ nanoseconds: Int64) -> Timeout { .init(nanoseconds) }
        @inlinable public static func seconds(_ seconds: Int64) -> Timeout { .init(seconds*1_000_000_000) }

        @inlinable public init(_ nanoseconds: Int64) {
            self.nanoseconds = nanoseconds
        }
    }

    /// A convenience type for all gpiod timestamp values.
    ///
    public struct Timestamp: Comparable, Sendable {
        public let nanoseconds: UInt64

        public init(nanoseconds: UInt64) {
            self.nanoseconds = nanoseconds
        }

        @inlinable public var duration: Duration { Duration.nanoseconds(nanoseconds) }

        @inlinable public func elapsedTimeSince(clock: Clock = .monotonic) -> Duration {
            clock.sinceEpoch - duration
        }

        public static func < (lhs: Timestamp, rhs: Timestamp) -> Bool {
            lhs.nanoseconds < rhs.nanoseconds
        }
    }

    /// A convenience type for the  responses to gpiod wait for event event calls.
    ///
    public enum WaitResponse: Int32, Sendable {
        case error = -1, timedOut, eventPending

        @inlinable internal var native: Int32 { self.rawValue }

        internal init(native: Int32) {
            guard let value = WaitResponse(rawValue: native) else { fatalError("Unhandled native value: \(native)") }
            self = value
        }
    }
}

