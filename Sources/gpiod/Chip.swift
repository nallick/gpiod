//
//  Chip.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

import Cgpiod

extension GPIO {

    // MARK: - Chip
    
    /// A reference to a specific GPIO hardware device.
    ///
    @safe public final class Chip {
        internal let native: OpaquePointer    // gpiod_chip

        public static let defaultPath: String = "/dev/gpiochip0"

        @inlinable public var info: Info { get throws { try Info(chip: self) }}
        public var devicePath: String { unsafe gpiod_chip_get_path(native).map { unsafe String(cString: $0) } ?? "" }
        public var fileDescriptor: Int32 { unsafe gpiod_chip_get_fd(native) }

        @inlinable public static func isDevice(at path: String) -> Bool {
            unsafe gpiod_is_gpiochip_device(path)
        }

        public init(path: String = Chip.defaultPath) throws {
            guard let chip = unsafe gpiod_chip_open(path) else { throw Failure.chipOpenFailed(path: path) }
            unsafe self.native = chip
        }

        deinit {
            unsafe gpiod_chip_close(native)
        }

        public func lineIndex(for name: String) -> Line.Index? {
            let response = unsafe gpiod_chip_get_line_offset_from_name(native, name)
            guard response >= 0 else { return nil }
            return Line.Index(response)
        }

        @inlinable public func lineInfo(at index: Line.Index) throws -> Line.Info {
            try Line.Info(chip: self, at: index)
        }

        @inlinable @discardableResult public func watchLineInfo(at index: Line.Index) throws -> Line.Info {
            try Line.Info(chip: self, watching: index)
        }

        public func unwatchLineInfo(at index: Line.Index) throws {
            let response = unsafe gpiod_chip_unwatch_line_info(native, index)
            guard response == 0 else { throw Failure.unwatchLineFailed(line: index) }
        }

        // Blocks when no events are available.
        //
        @inlinable public func readInfoEvent() throws -> Event.Info {
            try Event.Info(chip: self)
        }

        public func waitForInfoEvent(timeout: Timeout) -> WaitResponse {
            unsafe WaitResponse(rawValue: gpiod_chip_wait_info_event(native, timeout.nanoseconds)) ?? .error
        }

        public func requestLines(requestConfiguration: Line.Request.Configuration? = nil, lineConfiguration: Line.Configuration) throws -> Line.Request {
            try Line.Request(chip: self, requestConfiguration: requestConfiguration, lineConfiguration: lineConfiguration)
        }
    }
}


// MARK: - Chip.Info

extension GPIO.Chip {
    
    /// Information about a chip.
    ///
    @safe public final class Info {
        internal let native: OpaquePointer    // gpiod_chip_info

        public var name: String {  unsafe gpiod_chip_info_get_name(native).map { unsafe String(cString: $0) } ?? "" }
        public var label: String { unsafe gpiod_chip_info_get_label(native).map { unsafe String(cString: $0) } ?? "" }
        public var lineCount: Int { unsafe gpiod_chip_info_get_num_lines(native) }

        public init(chip: GPIO.Chip) throws {
            guard let info = unsafe gpiod_chip_get_info(chip.native) else { throw GPIO.Failure.chipGetInfoFailed(chip: chip.devicePath) }
            unsafe self.native = info
        }

        deinit {
            unsafe gpiod_chip_info_free(native)
        }
    }
}


// MARK: - CustomStringConvertible

extension GPIO.Chip: CustomStringConvertible {

    public var description: String {
        let name = try? info.name
        return name ?? "Unidentified chip at: \(devicePath)"
    }
}


// MARK: - Convenience Methods

extension GPIO.Chip {

    public func lineInfo(at indices: [GPIO.Line.Index]) throws -> [GPIO.Line.Info] {
        try indices.map { try lineInfo(at: $0) }
    }

    @discardableResult
    public func watchLineInfo(at indices: [GPIO.Line.Index]) throws -> [GPIO.Line.Info] {
        try indices.map { try watchLineInfo(at: $0) }
    }

    public func unwatchLineInfo(at indices: [GPIO.Line.Index]) throws {
        for index in indices { try unwatchLineInfo(at: index) }
    }

    public func requestLines(consumer: String? = nil, eventBufferSize: Int = 0, lineConfiguration: GPIO.Line.Configuration) throws -> GPIO.Line.Request {
        let requestConfiguration = try GPIO.Line.Request.Configuration(consumer: consumer, eventBufferSize: eventBufferSize)
        return try requestLines(requestConfiguration: requestConfiguration, lineConfiguration: lineConfiguration)
    }

    public func inputRequest(
        lines: [GPIO.Line.Index],
        activeLow: Bool? = nil,
        bias: GPIO.Line.Bias? = nil,
        consumer: String? = nil,
        debouncePeriod: Duration? = nil,
        drive: GPIO.Line.Drive? = nil,
        edgeDetection: GPIO.Line.Edge? = nil,
        eventBufferSize: Int = 0,
        eventClock: GPIO.Clock? = nil
    ) throws -> GPIO.Line.Request {
        let requestConfiguration = try GPIO.Line.Request.Configuration(consumer: consumer, eventBufferSize: eventBufferSize)
        let lineConfiguration = try GPIO.Line.Configuration(lines: lines, activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: .input, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock)
        return try requestLines(requestConfiguration: requestConfiguration, lineConfiguration: lineConfiguration)
    }

    public func outputRequest(
        lines: [GPIO.Line.Index],
        activeLow: Bool? = nil,
        consumer: String? = nil,
        initialValue: GPIO.Line.Value? = nil,
        initialValues: [GPIO.Line.Value]? = nil
    ) throws -> GPIO.Line.Request {
        let requestConfiguration = try GPIO.Line.Request.Configuration(consumer: consumer)
        let lineConfiguration = try GPIO.Line.Configuration(lines: lines, activeLow: activeLow, direction: .output, outputValue: initialValue, outputValues: initialValues)
        return try requestLines(requestConfiguration: requestConfiguration, lineConfiguration: lineConfiguration)
    }

    public func readAvailableInfoEvents() throws -> [GPIO.Event.Info] {

        var result = [GPIO.Event.Info]()
        loop: while true {
            do {
                switch waitForInfoEvent(timeout: .immediate) {
                    case .error: throw GPIO.Failure.readInfoEventFailed
                    case .timedOut: break loop
                    case .eventPending: result.append(try readInfoEvent())
                }
            } catch {
                guard result.isEmpty else { break  }  // don't propagate errors if we already have events to return
                throw error
            }
        }

        return result
    }
}
