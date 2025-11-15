//
//  Line.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

import Cgpiod

extension GPIO {

    // MARK: - Line

    public enum Line {

        public typealias Index = UInt32
        
        /// A convenience type for line bias values.
        ///
        public enum Bias: UInt32, Sendable {
            case asIs = 1, unknown, disabled, pullUp, pullDown

            @inlinable internal var native: gpiod_line_bias { gpiod_line_bias(self.rawValue) }

            internal init(native: gpiod_line_bias) {
                guard let value = Bias(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                self = value
            }
        }

        /// A convenience type for line drive values.
        ///
        public enum Drive: UInt32, Sendable {
            case pushPull = 1, openDrain, openSource

            @inlinable internal var native: gpiod_line_drive { gpiod_line_drive(self.rawValue) }

            internal init(native: gpiod_line_drive) {
                guard let value = Drive(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                self = value
            }
        }

        /// A convenience type for line direction values.
        ///
        public enum Direction: UInt32, Sendable {
            case asIs = 1, input, output

            @inlinable internal var native: gpiod_line_direction { gpiod_line_direction(self.rawValue) }

            internal init(native: gpiod_line_direction) {
                guard let value = Direction(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                self = value
            }
        }

        /// A convenience type for line edge values.
        ///
        public enum Edge: UInt32, Sendable {
            case none = 1, rising, falling, both

            @inlinable internal var native: gpiod_line_edge { gpiod_line_edge(self.rawValue) }

            internal init(native: gpiod_line_edge) {
                guard let value = Edge(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                self = value
            }
        }

        /// A convenience type for line values.
        ///
        public enum Value: Int32, Sendable {
            case error = -1, inactive, active

            @inlinable internal var native: gpiod_line_value { gpiod_line_value(self.rawValue) }

            internal init(native: gpiod_line_value) {
                guard let value = Value(rawValue: native.rawValue) else { fatalError("Unhandled native value: \(native.rawValue)") }
                self = value
            }

            @inlinable public func invert() -> Value {
                guard self != .error else { return .error }
                return (self == .inactive) ? .active : .inactive
            }

            @inlinable public mutating func toggle() {
                self = invert()
            }
        }


        // MARK: - Line.Configuration
        
        /// A collection of line settings and the indices they're associated with.
        ///
        @safe public final class Configuration {
            internal let native: OpaquePointer  // gpiod_line_config

            public var configuredLineCount: Int { unsafe gpiod_line_config_get_num_configured_offsets(native) }

            public var configuredLines: [Index] {
                let requestedCount = configuredLineCount
                guard requestedCount > 0 else { return [] }
                var indices = [Index](repeating: 0, count: requestedCount)
                let actualCount = unsafe gpiod_line_config_get_configured_offsets(native, &indices, requestedCount)
                indices.removeLast(requestedCount - actualCount)
                return indices
            }

            public init() throws {
                guard let configuraton = gpiod_line_config_new() else { throw Failure.lineConfigurationFailed }
                unsafe self.native = configuraton
            }

            deinit {
                unsafe gpiod_line_config_free(native)
            }

            public func reset() {
                unsafe gpiod_line_config_reset(native)
            }

            public func add(settings: Settings, at indices: [Index]) throws {
                guard unsafe gpiod_line_config_add_line_settings(native, indices, indices.count, settings.native) == 0 else {
                    throw Failure.lineConfigurationFailed }
            }

            @inlinable public func lineSettings(at index: Index) throws -> Settings {
                try Settings(configuration: self, at: index)
            }

            public func set(outputValues: [Value]) throws {
                if outputValues.isEmpty { return }
                let nativeValues = outputValues.map(\.native)
                guard unsafe gpiod_line_config_set_output_values(native, nativeValues, nativeValues.count) == 0 else {
                    throw Failure.lineConfigurationFailed }
            }
        }


        // MARK: - Line.Info
        
        /// Information about a line's configuration.
        ///
        @safe public final class Info {
            private let nativeReference: OpaquePointer  // gpiod_line_info
            private weak var owner: Event.Info?
            private let ownsNativeReference: Bool

            public var activeLow: Bool { unsafe gpiod_line_info_is_active_low(native) }
            public var bias: Bias { Bias(native: unsafe gpiod_line_info_get_bias(native)) }
            public var clock: GPIO.Clock { GPIO.Clock(native: unsafe gpiod_line_info_get_event_clock(native)) }
            public var consumer: String? { unsafe gpiod_line_info_get_consumer(native).map { unsafe String(cString: $0) } }
            public var debouncePeriod: Duration { .microseconds(unsafe gpiod_line_info_get_debounce_period_us(native)) }
            public var direction: Direction { (unsafe gpiod_line_info_get_direction(native) == Direction.input.native) ? .input : .output }
            public var drive: Drive { Drive(native: unsafe gpiod_line_info_get_drive(native)) }
            public var edgeDetection: Edge { Edge(native: unsafe gpiod_line_info_get_edge_detection(native)) }
            public var index: Index { unsafe gpiod_line_info_get_offset(native) }
            public var isDebounced: Bool { unsafe gpiod_line_info_is_debounced(native) }
            public var isUsed: Bool { unsafe gpiod_line_info_is_used(native) }
            public var name: String { unsafe gpiod_line_info_get_name(native).map { unsafe String(cString: $0) } ?? "" }

            internal var native: OpaquePointer {
                precondition(ownsNativeReference || owner != nil, "Invalid access of info beyond the life of its owner")
                return unsafe nativeReference
            }

            public init(chip: Chip, at index: Index) throws {
                guard let info = unsafe gpiod_chip_get_line_info(chip.native, index) else { throw Failure.lineInfoFailed(chip: chip.devicePath, line: index) }
                unsafe self.nativeReference = info
                self.ownsNativeReference = true
            }

            public init(chip: Chip, watching index: Index) throws {
                guard let info = unsafe gpiod_chip_watch_line_info(chip.native, index) else { throw Failure.lineInfoFailed(chip: chip.devicePath, line: index) }
                unsafe self.nativeReference = info
                self.ownsNativeReference = true
            }

            // Thread safety: This result is owned by the event and mustn't be operated on simultaneously.
            //      This restriction is enforced through via a weak owner reference (but this is susceptible to race conditions).
            //      Copy the result for use between threads as either a native or pure swift value (i.e., GPIO.LineInfo).
            //
            internal init(owner: Event.Info) {
                unsafe self.nativeReference = gpiod_info_event_get_line_info(owner.native)
                self.ownsNativeReference = false
                self.owner = owner
            }

            public init(copying original: Info) throws {
                guard let info = unsafe gpiod_line_info_copy(original.native) else { throw Failure.lineInfoCopyFailed }
                unsafe self.nativeReference = info
                self.ownsNativeReference = true
            }

            deinit {
                if ownsNativeReference { unsafe gpiod_line_info_free(nativeReference) }
            }
        }
    }
}


// MARK: - Convenience Methods

extension GPIO.Line.Configuration {

    public convenience init(
        lines: [GPIO.Line.Index],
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
        try self.init()

        let settings = try GPIO.Line.Settings(activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: direction, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock, outputValue: outputValue)
        try self.add(settings: settings, at: lines)
        if let outputValues = outputValues { try self.set(outputValues: outputValues) }
    }

    public func add(
        lines: [GPIO.Line.Index],
        activeLow: Bool? = nil,
        bias: GPIO.Line.Bias? = nil,
        debouncePeriod: Duration? = nil,
        direction: GPIO.Line.Direction? = nil,
        drive: GPIO.Line.Drive? = nil,
        edgeDetection: GPIO.Line.Edge? = nil,
        eventClock: GPIO.Clock? = nil,
        outputValue: GPIO.Line.Value? = nil
    ) throws {
        let settings = try GPIO.Line.Settings(activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: direction, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock, outputValue: outputValue)
        try add(settings: settings, at: lines)
    }
}
