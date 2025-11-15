//
//  Event.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

import Cgpiod

extension GPIO {

    public enum Event {

        // MARK: - Event.Edge
        
        /// An event indicating a value change on an input line (e.g. a rising or falling edge).
        ///
        @safe public final class Edge {
            private let nativeReference: OpaquePointer  // gpiod_edge_event
            private weak var owner: Buffer?
            private let ownsNativeReference: Bool

            public var type: EventType { unsafe EventType(native: gpiod_edge_event_get_event_type(native)) }
            public var timestamp: Timestamp { Timestamp(nanoseconds: unsafe gpiod_edge_event_get_timestamp_ns(native)) }
            public var lineIndex: Line.Index { unsafe gpiod_edge_event_get_line_offset(native) }
            public var globalSequenceNumber: UInt { unsafe gpiod_edge_event_get_global_seqno(native) }
            public var lineSequenceNumber: UInt { unsafe gpiod_edge_event_get_line_seqno(native) }

            internal var native: OpaquePointer {
                precondition(ownsNativeReference || owner != nil, "Invalid access of event beyond the life of its owner")
                return unsafe nativeReference
            }

            // Thread safety: This result is owned by the buffer and mustn't be operated on simultaneously.
            //      This restriction is enforced through via a weak owner reference (but this is susceptible to race conditions).
            //      Copy the result for use between threads as either a native or pure swift value (i.e., GPIO.EdgeEvent).
            //
            fileprivate init(owner: Buffer, at index: Buffer.Index) throws {
                guard let event = unsafe gpiod_edge_event_buffer_get_event(owner.native, index) else { throw Failure.edgeEventFromBufferFailed(index: index) }
                unsafe self.nativeReference = event
                self.ownsNativeReference = false
                self.owner = owner
            }

            public init(copying original: Edge) throws {
                guard let info = unsafe gpiod_edge_event_copy(original.native) else { throw Failure.edgeEventCopyFailed }
                unsafe self.nativeReference = info
                self.ownsNativeReference = true
           }

            deinit {
                if ownsNativeReference { unsafe gpiod_edge_event_free(nativeReference) }
            }


            // MARK: - Event.Edge.EventType
            
            /// A convenience type indicating the type of an edge event.
            ///
            public enum EventType: UInt32, Sendable {
                case risingEdge = 1, fallingEdge

                @inlinable internal var native: gpiod_edge_event_type { gpiod_edge_event_type(self.rawValue) }

                internal init(native: gpiod_edge_event_type) {
                    guard let value = EventType(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                    self = value
                }
            }


            // MARK: - Event.Edge.Buffer

            /// A memory object to read edge events into to extract from for consumption.
            ///
           @safe public final class Buffer {
               internal let native: OpaquePointer   // gpiod_edge_event_buffer

               public typealias Index = UInt

               public var capacity: Int { unsafe gpiod_edge_event_buffer_get_capacity(native) }
               public var eventCount: Int { unsafe gpiod_edge_event_buffer_get_num_events(native) }

               public init(capacity: Int) throws {
                   guard capacity >= 0, let buffer = gpiod_edge_event_buffer_new(capacity) else { throw Failure.edgeEventBufferFailed(capacity: capacity) }
                   unsafe self.native = buffer
               }

               deinit {
                   unsafe gpiod_edge_event_buffer_free(native)
               }

               public func event(at index: Index) throws -> Edge {
                   try Edge(owner: self, at: index)
               }

               public func events(in range: Range<Index>) throws -> [Edge] {
                   try range.map { try Edge(owner: self, at: $0) }
               }
            }
        }


        // MARK: - Event.Info

        /// An event indicating a change in a line's info (e.g., a line was requested or released).
        ///
        @safe public final class Info {
            internal let native: OpaquePointer  // gpiod_info_event

            public var type: EventType { unsafe EventType(native: gpiod_info_event_get_event_type(native)) }
            public var timestamp: Timestamp { Timestamp(nanoseconds: unsafe gpiod_info_event_get_timestamp_ns(native)) }
            public var lineInfo: Line.Info { Line.Info(owner: self) }    // see thread safety note on Line.Info.init()

            // Blocks when no events are available.
            //
            public init(chip: Chip) throws {
                guard let event = unsafe gpiod_chip_read_info_event(chip.native) else { throw Failure.readInfoEventFailed }
                unsafe self.native = event
            }

            deinit {
                unsafe gpiod_info_event_free(native)
            }


            // MARK: - Event.Info.EventType

            /// A convenience type indicating the type of an info event.
            ///
            public enum EventType: UInt32, Sendable {
                case lineRequested = 1, lineReleased, lineConfigurationChanged

                @inlinable internal var native: gpiod_info_event_type { gpiod_info_event_type(self.rawValue) }

                internal init(native: gpiod_info_event_type) {
                    guard let value = EventType(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                    self = value
                }
            }
        }
   }
}
