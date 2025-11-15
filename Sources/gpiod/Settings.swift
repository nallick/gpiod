//
//  Settings.swift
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

    // MARK: - Settings
    
    /// A collection of line state values used to set a line's configuration (e.g., input or output, etc.).
    ///
    @safe public final class Settings {
        internal let native: OpaquePointer  // gpiod_line_settings

        public var activeLow: Bool {
            get { unsafe gpiod_line_settings_get_active_low(native) }
            set { unsafe gpiod_line_settings_set_active_low(native, newValue) }
        }
        public var bias: Bias { Bias(native: unsafe gpiod_line_settings_get_bias(native)) }
        public var debouncePeriod: Duration {
            get { .microseconds(unsafe gpiod_line_settings_get_debounce_period_us(native)) }
            set { unsafe gpiod_line_settings_set_debounce_period_us(native, newValue.microseconds) }
        }
        public var direction: Direction { Direction(native: unsafe gpiod_line_settings_get_direction(native)) }
        public var drive: Drive { Drive(native: unsafe gpiod_line_settings_get_drive(native)) }
        public var edgeDetection: Edge { Edge(native: unsafe gpiod_line_settings_get_edge_detection(native)) }
        public var eventClock: GPIO.Clock { GPIO.Clock(native: unsafe gpiod_line_settings_get_event_clock(native)) }
        public var outputValue: Value { Value(native: unsafe gpiod_line_settings_get_output_value(native)) }

        public init() throws {
            guard let settings = gpiod_line_settings_new() else { throw GPIO.Failure.lineSettingsFailed }
            unsafe self.native = settings
        }

        public init(configuration: Configuration, at index: Index) throws {
            guard let settings = unsafe gpiod_line_config_get_line_settings(configuration.native, index) else { throw GPIO.Failure.lineConfigurationGetSettingsFailed(line: index) }
            unsafe self.native = settings
        }

        public init(copying original: Settings) throws {
            guard let settings = unsafe gpiod_line_settings_copy(original.native) else { throw GPIO.Failure.lineSettingsCopyFailed }
            unsafe self.native = settings
        }

        deinit {
            unsafe gpiod_line_settings_free(native)
        }

        public func set(bias: Bias) throws {
            guard unsafe gpiod_line_settings_set_bias(native, bias.native) == 0 else {
                throw GPIO.Failure.lineSettingsBiasFailed(bias: bias)
            }
        }

        public func set(direction: Direction) throws {
            guard unsafe gpiod_line_settings_set_direction(native, direction.native) == 0 else {
                throw GPIO.Failure.lineSettingsDirectionFailed(direction: direction)
            }
        }

        public func set(drive: Drive) throws {
            guard unsafe gpiod_line_settings_set_drive(native, drive.native) == 0 else {
                throw GPIO.Failure.lineSettingsDriveFailed(drive: drive)
            }
        }

        public func set(edgeDetection: Edge) throws {
            guard unsafe gpiod_line_settings_set_edge_detection(native, edgeDetection.native) == 0 else {
                throw GPIO.Failure.lineSettingsEdgeDetectionFailed(edge: edgeDetection)
            }
        }

        public func set(eventClock: GPIO.Clock) throws {
            guard unsafe gpiod_line_settings_set_event_clock(native, eventClock.native) == 0 else {
                throw GPIO.Failure.lineSettingsEventClockFailed(clock: eventClock)
            }
        }

        public func set(outputValue: Value) throws {
            guard unsafe gpiod_line_settings_set_output_value(native, outputValue.native) == 0 else {
                throw GPIO.Failure.lineSettingsOutputValueFailed(value: outputValue)
            }
        }

        public func reset() {
            unsafe gpiod_line_settings_reset(native)
        }
    }
}


// MARK: - Convenience Methods

extension GPIO.Line.Settings {

    public convenience init(
        activeLow: Bool? = nil,
        bias: GPIO.Line.Bias? = nil,
        debouncePeriod: Duration? = nil,
        direction: GPIO.Line.Direction? = nil,
        drive: GPIO.Line.Drive? = nil,
        edgeDetection: GPIO.Line.Edge? = nil,
        eventClock: GPIO.Clock? = nil,
        outputValue: GPIO.Line.Value? = nil
    ) throws {
        try self.init()

        if let activeLow { self.activeLow = activeLow }
        if let bias { try set(bias: bias) }
        if let debouncePeriod { self.debouncePeriod = debouncePeriod }
        if let direction { try set(direction: direction) }
        if let drive { try set(drive: drive) }
        if let edgeDetection { try set(edgeDetection: edgeDetection) }
        if let eventClock { try set(eventClock: eventClock) }
        if let outputValue { try set(outputValue: outputValue) }
    }
}
