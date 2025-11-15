//
//  Request.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

import Cgpiod

#if canImport(FoundationExtensions)
import FoundationExtensions
#else
import Foundation
#endif

extension GPIO.Line {

    // MARK: - Request
    
    /// Gets and sets values of a line and registers for edge events.
    ///
    @safe public final class Request {
        internal let native: OpaquePointer  // gpiod_line_request

        public var chipName: String { unsafe gpiod_line_request_get_chip_name(native).map { unsafe String(cString: $0) } ?? "" }
        public var fileDescriptor: Int32 { unsafe gpiod_line_request_get_fd(native) }
        public var requestedLineCount: Int { unsafe gpiod_line_request_get_num_requested_lines(native) }

        public var requestedLines: [Index] {
            let requestedCount = unsafe gpiod_line_request_get_num_requested_lines(native)
            guard requestedCount > 0 else { return [] }
            var indices = [Index](repeating: 0, count: requestedCount)
            let actualCount = unsafe gpiod_line_request_get_requested_offsets(native, &indices, requestedCount)
            indices.removeLast(requestedCount - actualCount)
            return indices
        }

        public init(chip: GPIO.Chip, requestConfiguration: Configuration? = nil, lineConfiguration: GPIO.Line.Configuration) throws {
            guard let request = unsafe gpiod_chip_request_lines(chip.native, requestConfiguration?.native, lineConfiguration.native) else { throw GPIO.Failure.requestLineFailed }
            unsafe self.native = request
        }

        deinit {
            unsafe gpiod_line_request_release(native)
        }

        @inlinable public func isActive(at index: Index) throws -> Bool {
            try value(at: index) == .active
        }

        @inlinable public func isInactive(at index: Index) throws -> Bool {
            try value(at: index) == .inactive
        }

        // This fails if the line indices in the new configuration don't match self.requestedLines.
        //
        public func reconfigureLines(with configuration: GPIO.Line.Configuration) throws {
            guard unsafe gpiod_line_request_reconfigure_lines(native, configuration.native) == 0 else {
                throw GPIO.Failure.requestConfigurationFailed
            }
        }

        public func set(value: Value, at index: Index) throws {
            guard unsafe gpiod_line_request_set_value(native, index, value.native) == 0 else {
                throw GPIO.Failure.lineSetValueFailed(line: index)
            }
        }

        public func set(values: [Value]) throws {
            guard unsafe gpiod_line_request_set_values(native, values.map { $0.native } ) == 0 else {
                throw GPIO.Failure.lineSetValuesFailed
            }
        }

        public func set(values: [Value], at indices: [Index]) throws {
            guard indices.count == values.count else { throw GPIO.Failure.lineSetValuesFailed }
            let nativeValues = values.map(\.native)
            guard unsafe gpiod_line_request_set_values_subset(native, indices.count, indices, nativeValues) == 0 else {
                throw GPIO.Failure.lineSetValuesFailed
            }
        }

        public func set(_ indexedValues: [(index: Index, value: Value)]) throws {
            let (indices, values) = indexedValues.reduce(into: ([Index](), [gpiod_line_value]())) {
                $0.0.append($1.index)
                $0.1.append($1.value.native)
            }
            guard unsafe gpiod_line_request_set_values_subset(native, indexedValues.count, indices, values) == 0 else {
                throw GPIO.Failure.lineSetValuesFailed
            }
        }

        public func value(at index: Index) throws -> Value {
            let nativeValue = unsafe gpiod_line_request_get_value(native, index)
            guard let result = Value(rawValue: nativeValue.rawValue) else { throw GPIO.Failure.unknown(detail: "Unknonwn value response: \(nativeValue)")}
            guard result != .error else { throw GPIO.Failure.lineGetValueFailed(error: errno) }
            return result
        }

        public func valueNoThrow(at index: Index) -> Value {
            let nativeValue = unsafe gpiod_line_request_get_value(native, index)
            return Value(rawValue: nativeValue.rawValue) ?? .error
        }

        public func values() throws -> [Value] {
            let count = unsafe gpiod_line_request_get_num_requested_lines(native)
            guard count > 0 else { return [] }
            let nativeArray = UnsafeMutablePointer<gpiod_line_value>.allocate(capacity: count)
            defer { unsafe nativeArray.deallocate() }
            guard unsafe gpiod_line_request_get_values(native, nativeArray) == 0 else { throw GPIO.Failure.lineGetValueFailed(error: errno) }
            return unsafe UnsafeBufferPointer(start: nativeArray, count: count).map { Value(rawValue: $0.rawValue) ?? .error }
        }

        public func values(at indices: [Index]) throws -> [Value] {
            let count = indices.count
            guard count > 0 else { return [] }
            let nativeArray = UnsafeMutablePointer<gpiod_line_value>.allocate(capacity: count)
            defer { unsafe nativeArray.deallocate() }
            guard unsafe gpiod_line_request_get_values_subset(native, count, indices, nativeArray) == 0 else { throw GPIO.Failure.lineGetValueFailed(error: errno) }
            return unsafe UnsafeBufferPointer(start: nativeArray, count: count).map { Value(rawValue: $0.rawValue) ?? .error }
        }

        // Blocks when no events are available, so will never return zero.
        //
        public func readEdgeEvents(into buffer: GPIO.Event.Edge.Buffer, maximumCount: Int = 0) throws -> UInt {
            let maximumCount = (maximumCount > 0) ? maximumCount : buffer.capacity
            let result = unsafe gpiod_line_request_read_edge_events(native, buffer.native, maximumCount)
            guard result >= 0 else { throw GPIO.Failure.readEdgeEventsFailed }
            return UInt(result)
        }

        public func waitForEdgeEvents(timeout: GPIO.Timeout) -> GPIO.WaitResponse {
            let response = unsafe gpiod_line_request_wait_edge_events(native, timeout.nanoseconds)
            return GPIO.WaitResponse(native: response)
        }


        // MARK: - Request.Configuration
        
        /// A collection of request parameters used to set a request's configuration.
        ///
        @safe public final class Configuration {
            internal let native: OpaquePointer  // gpiod_request_config

            public var consumer: String {
                get { unsafe gpiod_request_config_get_consumer(native).map { unsafe String(cString: $0) } ?? "" }
                set { unsafe gpiod_request_config_set_consumer(native, newValue) }
            }

            public var eventBufferSize: Int {
                get { unsafe gpiod_request_config_get_event_buffer_size(native) }
                set { unsafe gpiod_request_config_set_event_buffer_size(native, newValue) }
            }

            public init() throws {
                guard let configuraton = gpiod_request_config_new() else { throw GPIO.Failure.requestConfigurationFailed }
                unsafe self.native = configuraton
            }

            deinit {
                unsafe gpiod_request_config_free(native)
            }
        }
    }
}


// MARK: - Convenience Methods

extension GPIO.Line.Request {

    public func readAvailableEdgeEvents(buffer: GPIO.Event.Edge.Buffer, maximumCount: Int = 0) throws -> UInt {
        switch waitForEdgeEvents(timeout: .immediate) {
            case .error: throw GPIO.Failure.readEdgeEventsFailed
            case .timedOut: return 0
            case .eventPending: return try readEdgeEvents(into: buffer, maximumCount: maximumCount)
        }
    }

    public func reconfigureLines(
        activeLow: Bool? = nil,
        bias: GPIO.Line.Bias? = nil,
        debouncePeriod: Duration? = nil,
        direction: GPIO.Line.Direction? = nil,
        drive: GPIO.Line.Drive? = nil,
        edgeDetection: GPIO.Line.Edge? = nil,
        eventClock: GPIO.Clock? = nil,
        outputValue: GPIO.Line.Value? = nil,
        outputValues: [GPIO.Line.Value]? = nil
    ) throws {
        let indices = requestedLines
        let configuration = try GPIO.Line.Configuration(lines: indices, activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: direction, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock, outputValue: outputValue, outputValues: outputValues)
        try reconfigureLines(with: configuration)
    }
}

extension GPIO.Line.Request.Configuration {

    public convenience init?(consumer: String? = nil, eventBufferSize: Int = 0) throws {
        if consumer == nil, eventBufferSize == 0 { return nil }

        try self.init()

        if let consumer = consumer { self.consumer = consumer }
        if eventBufferSize != 0 { self.eventBufferSize = eventBufferSize }
    }
}
