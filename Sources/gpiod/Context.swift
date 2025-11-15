//
//  Context.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

///  Note that libgpiod is not thread safe. When working with multiple execution threads, proper thread hygiene must be provided to ensure chip instances and the objects
///  derived from them are accessed safely. For example, this can be accomplished with GCD queues, mutexes, or semaphores. Alternately, GPIO.Context provides a
///  thread safe isolation context for Swift Concurrency using an Actor. GPIO.Context isolates and manages a chip, a line request, and all the objects related to them.
///
///  GPIO.Context uses a builder pattern for creating GPIO line requests, abstracting away line settings and configuration objects. To build a line request, call add() one
///  or more times to specify the lines and their configuration. When all of the desired lines are specified, the request can be built explicitly using buildRequest(), or
///  implicitly by making a call that requires a line request (e.g., getting or setting a value). Once a request is built, either implicitly or explicitly, the build state is reset so
///  new calls to add() start preparing to build a new request configuration. A new configuration will be required after the current request is reset via resetLineRequest(),
///  or the current request is reconfigured via reconfigureLines().
///
///  To monitor events, GPIO.Context provides asynchronous streams which provide either edge or info events continuously until the stream is canceled or an error occurs.
///

import Cgpiod

extension GPIO {

    public typealias EdgeEventStream = AsyncThrowingStream<EdgeEvent, Error>
    public typealias InfoEventStream = AsyncThrowingStream<InfoEvent, Error>

    // MARK: - Context

    /// A thread safe isolation context to manage a chip, a line request, and all the objects related to them.
    ///
    public actor Context {
        public let consumer: String?
        public let kernelEventBufferSize: Int    // zero implies the use of the default size
        public let eventBufferCapacity: UInt     // zero implies the use of the default capacity

        private let chip: Chip
        private var lineRequest: Line.Request?
        private var pendingLineConfiguration = [(settings: Line.Settings, indices: [Line.Index])]()
        private var eventBuffer: Event.Edge.Buffer?

        public var requestedLines: [Line.Index] { lineRequest?.requestedLines ?? [] }
        public var requestedLineCount: Int { lineRequest?.requestedLineCount ?? 0 }
        public var pendingLinesToRequest: [Line.Index] { pendingLineConfiguration.flatMap(\.indices) }
        public var pendingLineCount: Int { pendingLineConfiguration.reduce(0) { $0 + $1.indices.count } }

        /// Creates a new context with a chip, and specifies optional buffer sizes, and a consumer string.
        ///
        /// - Parameters:
        ///   - chip: The file path of the GPIO device.
        ///   - consumer: An optional string added to any line request configurations.
        ///   - kernelEventBufferSize: The size of the GPIO kernel event buffer. Zero indicates the default, and a large number will be truncated by libgpiod.
        ///   - eventBufferCapacity: The capacity of any edge event buffer to be created. Zero indicates the default capacity.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        public init(chip path: String = Chip.defaultPath, consumer: String? = nil, kernelEventBufferSize: Int = 0, eventBufferCapacity: UInt = 0) throws {
            self.chip = try Chip(path: path)
            self.consumer = consumer
            self.kernelEventBufferSize = kernelEventBufferSize
            self.eventBufferCapacity = eventBufferCapacity
        }

        /// Adds a list of line indices, with associated configuration options, to the line request builder. These will be added to the next line request configuration built.
        ///
        /// - Parameters:
        ///   - lines: The line indices to configuration when building the next line request.
        ///   - activeLow: The lines use inverted logic, active low rather than high.
        ///   - bias: Lines can be unchanged, disabled, or for input, pulled up or down.
        ///   - debouncePeriod: The time duration for input debounce.
        ///   - direction: Lines can be unchanged, input, or output.
        ///   - drive: Lines can be driven in various ways.
        ///   - edgeDetection: Input lines can detect rising edges, falling edges, or both.
        ///   - eventClock: A variety of clocks can be used.
        ///   - outputValue: Line output can be preconfigured to active or inactive.
        ///   - outputValues: A list of output values to match the requested line indices above. This must contain a value for every requested line. If provided, this overrides the previous output value parameter.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Note: Apart from the line indices, all of the above parameters are optional, and each tends to be specific to either input or output lines.
        ///
        public func add(
            lines: [Line.Index],
            activeLow: Bool? = nil,
            bias: Line.Bias? = nil,
            debouncePeriod: Duration? = nil,
            direction: Line.Direction? = nil,
            drive: Line.Drive? = nil,
            edgeDetection: Line.Edge? = nil,
            eventClock: GPIO.Clock? = nil,
            outputValue: Line.Value? = nil,
            outputValues: [Line.Value]? = nil
        ) throws {
            let settings = try Line.Settings(activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: direction, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock, outputValue: outputValue)
            if let outputValues {
                // add a unique settings object for each set of lines with a specific output value
                var availableSettings: Line.Settings? = settings
                guard let indicesByValue = Dictionary(values: outputValues, at: lines) else { throw Failure.requestConfigurationFailed }
                for (value, uniqueIndices) in indicesByValue {
                    let uniqueSettings = try availableSettings ?? Line.Settings(copying: settings)
                    try uniqueSettings.set(outputValue: value)
                    pendingLineConfiguration.append((settings: uniqueSettings, indices: uniqueIndices))
                    availableSettings = nil
                }
            } else {
                pendingLineConfiguration.append((settings: settings, indices: lines))
            }
        }

        /// Build a new line request from the current pending line configuration, if no request currently exists.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Note: This clears the pending line configuration, and happens implicitly before making a call that requires a line request.
        ///
        public func buildRequest() throws {
            _ = try request
        }

        /// Creates an asynchronous edge event stream.
        ///
        /// - Parameters:
        ///   - pollPeriod: The time to wait between polls while polling for new events.
        ///   - tolerance: The poll period tolerance for drift.
        ///   - timeout: The optional time to run before throwing Failure.eventStreamTimeout from the stream. This is only checked after processing all available events.
        ///
        /// - Returns: A new asynchronous edge event stream.
        ///
        /// - Note: The current line request must be configured with input lines that have edge detection enabled.
        ///
        public func edgeEventStream(pollPeriod: Duration = .milliseconds(10), tolerance: Duration = .milliseconds(1), timeout: Duration? = nil) -> EdgeEventStream {
            let deadline = timeout.map { ContinuousClock.Instant.now + $0 }
            return EdgeEventStream { continuation in
                let task = Task {
                    do {
                        let request = try self.request
                        let eventBuffer = try self.buffer

                        while true {
                            let count = try request.readAvailableEdgeEvents(buffer: eventBuffer, maximumCount: Int(eventBufferCapacity))
                            if count > 0 {
                                let events = try eventBuffer.events(in: 0 ..< count)
                                for event in events {
                                    if Task.isCancelled { break }
                                    continuation.yield(EdgeEvent(native: event))
                                }
                            }

                            if let deadline, deadline <= ContinuousClock.Instant.now { throw GPIO.Failure.eventStreamTimeout }
                            try await Task.sleep(for: pollPeriod, tolerance: tolerance)
                        }
                    } catch is CancellationError {
                        // finish normally
                    } catch {
                        continuation.finish(throwing: error)
                        return
                    }
                    continuation.finish()
                }

                continuation.onTermination = { _ in task.cancel() }
            }
        }

        /// Determines if a requested line is currently active.
        ///
        /// - Parameter index: The line index.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Returns: true if the line is active; false otherwise.
        ///
        public func isActive(at index: Line.Index) throws -> Bool {
            return try request.isActive(at: index)
        }

        /// Determines if a requested line is currently inactive.
        ///
        /// - Parameter index: The line index.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Returns: true if the line is inactive; false otherwise.
        ///
        public func isInactive(at index: Line.Index) throws -> Bool {
            return try request.isInactive(at: index)
        }

        /// Reads any line edge events currently available for processing, without blocking.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Returns: A list of edge events, which may be empty.
        ///
        public func readAvailableEdgeEvents() throws -> [GPIO.EdgeEvent] {
            let eventBuffer = try buffer
            let count = try request.readAvailableEdgeEvents(buffer: eventBuffer, maximumCount: Int(eventBufferCapacity))
            return try eventBuffer.events(in: 0 ..< count).map { GPIO.EdgeEvent(native: $0) }
        }

        /// Reconfigure the current line request with the pending line request configuration waiting to be built.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Note: This fails if the request hasn't been built yet, or if self.pendingLinesToRequest.count doesn't match self.requestedLineCount.
        ///
        public func reconfigureLines() throws {
            guard let lineRequest else { throw Failure.requestDoesNotExist }
            try lineRequest.reconfigureLines(with: try lineConfiguration)
        }

        /// Release any current edge event buffer.
        ///
        /// - Note: Any existing edge event streams have captured the buffer present when they were created, which they will continue to use.
        ///
        public func releaseEventBuffer() {
            eventBuffer = nil   // note:
        }

        /// Release any current edge event buffer.
        ///
        public func releaseLineRequest() {
            lineRequest = nil
        }

        /// Reset any pending request lines waiting for the next request build.
        ///
        public func resetPendingRequestLines() {
            pendingLineConfiguration.removeAll()
        }

        /// Build a new line request after adding configuration options to the pending line configuration, if no request currently exists.
        ///
        /// - Parameters:
        ///   - lines: The line indices to configuration when building the next line request.
        ///   - activeLow: The lines use inverted logic, active low rather than high.
        ///   - bias: Lines can be unchanged, disabled, or for input, pulled up or down.
        ///   - debouncePeriod: The time duration for input debounce.
        ///   - direction: Lines can be unchanged, input, or output.
        ///   - drive: Lines can be driven in various ways.
        ///   - edgeDetection: Input lines can detect rising edges, falling edges, or both.
        ///   - eventClock: A variety of clocks can be used.
        ///   - outputValue: Line output can be preconfigured to active or inactive.
        ///   - outputValues: A list of output values to match the requested line indices above. This must contain a value for every requested line. If provided, this overrides the previous output value parameter.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Note: Apart from the line indices, all of the above parameters are optional, and each tends to be specific to either input or output lines.
        ///
        public func request(
            lines: [Line.Index],
            activeLow: Bool? = nil,
            bias: Line.Bias? = nil,
            debouncePeriod: Duration? = nil,
            direction: Line.Direction? = nil,
            drive: Line.Drive? = nil,
            edgeDetection: Line.Edge? = nil,
            eventClock: GPIO.Clock? = nil,
            outputValue: Line.Value? = nil,
            outputValues: [Line.Value]? = nil
        ) throws {
            try add(lines: lines, activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: direction, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock, outputValue: outputValue, outputValues: outputValues)
            try buildRequest()
        }

        /// Set the value of a single output line.
        ///
        /// - Parameters:
        ///   - value: The new line value.
        ///   - index: The line index.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        public func set(value: Line.Value, at index: Line.Index) throws {
            try request.set(value: value, at: index)
        }

        /// Set the values of all of the lines configured in the current line request..
        ///
        /// - Parameters:
        ///   - values: The new line values.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        public func set(values: [Line.Value]) throws {
            try request.set(values: values)
        }

        /// Set the values of multiple lines configured in the current line request..
        ///
        /// - Parameters:
        ///   - value: The new line values.
        ///   - indices: The line indices.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        public func set(values: [Line.Value], at indices: [Line.Index]) throws {
            try request.set(values: values, at: indices)
        }

        /// Set the values of multiple lines configured in the current line request..
        ///
        /// - Parameters:
        ///   - indexedValues: A list of index, value pairs to set.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        public func set(_ indexedValues: [(index: Line.Index, value: Line.Value)]) throws {
            try request.set(indexedValues)
        }

        /// Get the current value of a single line configured in the current line request.
        ///
        /// - Parameters:
        ///   - index: The line index.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Returns: The line value.
        ///
        public func value(at index: Line.Index) throws -> Line.Value {
            try request.value(at: index)
        }

        /// Get the current value of a single line configured in the current line request.
        ///
        /// - Parameters:
        ///   - index: The line index.
        ///
        /// - Returns: The line value or Line.Value.error.
        ///
        public func valueNoThrow(at index: Line.Index) -> Line.Value {
            (try? request.valueNoThrow(at: index)) ?? .error
        }

        /// Get the values of all of the lines configured in the current line request..
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Returns: The line values.
        ///
        public func values() throws -> [Line.Value] {
            try request.values()
        }

        /// Get the current values of multiple lines configured in the current line request.
        ///
        /// - Parameters:
        ///   - indices: The line indices.
        ///
        /// - Throws: Any errors encountered as GPIO.Failure.
        ///
        /// - Returns: The line values.
        ///
        public func values(at indices: [Line.Index]) throws -> [Line.Value] {
            try request.values(at: indices)
        }

        /// Perform an operation with this isolation context, allowing multiple calls to this context using a single await.
        ///
        /// - Parameter operation: The closure to perform in isolation.
        ///
        /// - Throws: Any errors generated by the operation.
        ///
        /// For example:
        ///
        ///     let device = GPIO.Context()
        ///     try await device.withIsolatedContext { context in
        ///         try context.add(lines: [10, 11, 12], direction: .input)
        ///         try context.add(lines: [20, 21], direction: .output)
        ///     }
        ///
        public func withIsolatedContext<Result: Sendable>(_ operation: @Sendable (_ context: isolated Context) throws -> Result) throws -> Result {
            try operation(self)
        }
    }
}


// MARK: - Chip Extensions

extension GPIO.Context {

    public var devicePath: String { chip.devicePath }
    public var fileDescriptor: Int32 { chip.fileDescriptor }

    /// Get  information about the receiver's chip.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Returns: The chip information.
    ///
    public var chipInfo: GPIO.ChipInfo {
        get throws {
            GPIO.ChipInfo(native: try chip.info)
        }
    }

    /// Get the index of the line with a specified name..
    ///
    /// - Parameters:
    ///   - name: The line name.
    ///
    /// - Returns: The line index, or Optional.none.
    ///
    public func lineIndex(for name: String) -> GPIO.Line.Index? {
        chip.lineIndex(for: name)
    }

    /// Get information about a line on the receiver's chip.
    ///
    /// - Parameters:
    ///   - index: The line index.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Returns: The line information.
    ///
    public func lineInfo(at index: GPIO.Line.Index) throws -> GPIO.LineInfo {
        try GPIO.LineInfo(native: chip.lineInfo(at: index))
    }

    /// Get information about multiple lines on the receiver's chip.
    ///
    /// - Parameters:
    ///   - indices: The line indices.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Returns: The line information.
    ///
    public func lineInfo(at indices: [GPIO.Line.Index]) throws -> [GPIO.LineInfo] {
        try chip.lineInfo(at: indices).map { GPIO.LineInfo(native: $0) }
    }

    /// Creates an asynchronous line info event stream.
    ///
    /// - Parameters:
    ///   - lines: The line indices.
    ///   - pollPeriod: The time to wait between polls while polling for new events.
    ///   - tolerance: The poll period tolerance for drift.
    ///   - timeout: The optional time to run before throwing Failure.eventStreamTimeout from the stream. This is only checked after processing all available events.
    ///
    /// - Returns: A new asynchronous info event stream.
    ///
    public func infoEventStream(lines: [GPIO.Line.Index], pollPeriod: Duration = .milliseconds(10), tolerance: Duration = .milliseconds(1), timeout: Duration? = nil) -> GPIO.InfoEventStream {
        let deadline = timeout.map { ContinuousClock.Instant.now + $0 }
        return GPIO.InfoEventStream { continuation in
            let task = Task {
                do {
                    try chip.watchLineInfo(at: lines)
                    defer { try? chip.unwatchLineInfo(at: lines) }

                    while true {
                        let events = try chip.readAvailableInfoEvents()
                        for event in events {
                            if Task.isCancelled { break }
                            continuation.yield(GPIO.InfoEvent(native: event))
                        }

                        if let deadline, deadline <= ContinuousClock.Instant.now { throw GPIO.Failure.eventStreamTimeout }
                        try await Task.sleep(for: pollPeriod, tolerance: tolerance)
                    }
                } catch is CancellationError {
                    // finish normally
                } catch {
                    continuation.finish(throwing: error)
                    return
                }
                continuation.finish()
            }

            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Reads any line info events currently available for processing, without blocking.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Returns: A list of info events, which may be empty.
    ///
    public func readAvailableInfoEvents() throws -> [GPIO.InfoEvent] {
        try chip.readAvailableInfoEvents().map { GPIO.InfoEvent(native: $0) }
    }

    /// Watch for information about a line on the receiver's chip, as info events.
    ///
    /// - Parameters:
    ///   - index: The line index.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Returns: The current line information.
    ///
    @discardableResult public func watchLineInfo(at index: GPIO.Line.Index) throws -> GPIO.LineInfo {
        GPIO.LineInfo(native: try chip.watchLineInfo(at: index))
    }

    /// Watch for information about multiple lines on the receiver's chip, as info events.
    ///
    /// - Parameters:
    ///   - indices: The line indices.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Returns: The current line information.
    ///
    @discardableResult public func watchLineInfo(at indices: [GPIO.Line.Index]) throws -> [GPIO.LineInfo] {
        try chip.watchLineInfo(at: indices).map { GPIO.LineInfo(native: $0) }
    }

    /// Stop watching for information about a line on the receiver's chip.
    ///
    /// - Parameters:
    ///   - index: The line index.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    public func unwatchLineInfo(at index: GPIO.Line.Index) throws {
        try chip.unwatchLineInfo(at: index)
    }

    /// Stop watching for information about multiple lines on the receiver's chip.
    ///
    /// - Parameters:
    ///   - indices: The line indices.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    public func unwatchLineInfo(at indices: [GPIO.Line.Index]) throws {
        try chip.unwatchLineInfo(at: indices)
    }
}


// MARK: - Convenience Methods

extension GPIO.Context {

    /// Creates a new context with a chip, the standard Context options, and additional line request configuration options.
    ///
    /// - Parameters:
    ///   - activeLow: The lines use inverted logic, active low rather than high.
    ///   - bias: Lines can be unchanged, disabled, or for input, pulled up or down.
    ///   - chip: The file path of the GPIO device.
    ///   - consumer: An optional string added to any line request configurations.
    ///   - debouncePeriod: The time duration for input debounce.
    ///   - direction: Lines can be unchanged, input, or output.
    ///   - drive: Lines can be driven in various ways.
    ///   - eventBufferCapacity: The capacity of any edge event buffer to be created. Zero indicates the default.
    ///   - edgeDetection: Input lines can detect rising edges, falling edges, or both.
    ///   - eventClock: A variety of clocks can be used.
    ///   - kernelEventBufferSize: The size of the GPIO kernel event buffer. Zero indicates the default, and a large number will be truncated by libgpiod.
    ///   - lines: The line indices to configuration when building the next line request.
    ///   - outputValue: Line output can be preconfigured to active or inactive.
    ///   - outputValues: A list of output values to match the requested line indices above. This must contain a value for every requested line. If provided, this overrides the previous output value parameter.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Note: Apart from the line indices and chip path, all of the above parameters are optional, and each request option tends to be specific to either input or output lines.
    ///
    public init(
        activeLow: Bool? = nil,
        bias: GPIO.Line.Bias? = nil,
        chip path: String = GPIO.Chip.defaultPath,
        consumer: String? = nil,
        debouncePeriod: Duration? = nil,
        direction: GPIO.Line.Direction? = nil,
        drive: GPIO.Line.Drive? = nil,
        eventBufferCapacity: UInt = 0,
        edgeDetection: GPIO.Line.Edge? = nil,
        eventClock: GPIO.Clock? = nil,
        kernelEventBufferSize: Int = 0,
        lines: [GPIO.Line.Index],
        outputValue: GPIO.Line.Value? = nil,
        outputValues: [GPIO.Line.Value]? = nil
    ) async throws {
        try self.init(chip: path, consumer: consumer, kernelEventBufferSize: kernelEventBufferSize, eventBufferCapacity: eventBufferCapacity)
        try self.add(lines: lines, activeLow: activeLow, bias: bias, debouncePeriod: debouncePeriod, direction: direction, drive: drive, edgeDetection: edgeDetection, eventClock: eventClock, outputValue: outputValue, outputValues: outputValues)
    }

    /// Creates a new context with a chip, the standard Context options, and a Context configuration.
    ///
    /// - Parameters:
    ///   - chip: The file path of the GPIO device.
    ///   - configuration: The context configuration.
    ///   - consumer: An optional string added to any line request configurations.
    ///   - eventBufferCapacity: The capacity of any edge event buffer to be created. Zero indicates the default.
    ///   - kernelEventBufferSize: The size of the GPIO kernel event buffer. Zero indicates the default, and a large number will be truncated by libgpiod.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Note: Apart from the line indices and chip path, all of the above parameters are optional, and each request option tends to be specific to either input or output lines.
    ///
    public init(
        chip path: String = GPIO.Chip.defaultPath,
        configuration: GPIO.Context.Configuration,
        consumer: String? = nil,
        eventBufferCapacity: UInt = 0,
        kernelEventBufferSize: Int = 0
    ) async throws {
        try self.init(chip: path, consumer: consumer, kernelEventBufferSize: kernelEventBufferSize, eventBufferCapacity: eventBufferCapacity)
        try self.add(configuration: configuration)
    }

    /// Adds a context configuration to the line request builder. This will be added to the next line request configuration built.
    ///
    /// - Parameters:
    ///   - configuration: The context configuration.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    public func add(configuration: GPIO.Context.Configuration) throws {
        try add(lines: configuration.lines, activeLow: configuration.activeLow, bias: configuration.bias, debouncePeriod: configuration.debouncePeriod, direction: configuration.direction, drive: configuration.drive, edgeDetection: configuration.edgeDetection, eventClock: configuration.eventClock, outputValue: configuration.outputValue, outputValues: configuration.outputValues)
    }

    /// Reconfigure the current line request after adding a context configuration to the line request builder.
    ///
    /// - Parameters:
    ///   - configuration: The context configuration.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    /// - Note: This fails if the request hasn't been built yet, or if self.pendingLinesToRequest.count doesn't match self.requestedLineCount.
    ///
    public func reconfigureLines(with configuration: GPIO.Context.Configuration) throws {
        try add(configuration: configuration)
        try reconfigureLines()
    }

    /// Build a new line request after adding a context configuration to the pending line configuration, if no request currently exists.
    ///
    /// - Parameters:
    ///   - configuration: The context configuration.
    ///
    /// - Throws: Any errors encountered as GPIO.Failure.
    ///
    public func request(configuration: GPIO.Context.Configuration) throws {
        try request(lines: configuration.lines, activeLow: configuration.activeLow, bias: configuration.bias, debouncePeriod: configuration.debouncePeriod, direction: configuration.direction, drive: configuration.drive, edgeDetection: configuration.edgeDetection, eventClock: configuration.eventClock, outputValue: configuration.outputValue, outputValues: configuration.outputValues)
    }

    /// A convenience type for setting line configuration.
    ///
    public struct Configuration: Sendable {
        public let activeLow: Bool?
        public let bias: GPIO.Line.Bias?
        public let debouncePeriod: Duration?
        public let direction: GPIO.Line.Direction?
        public let drive: GPIO.Line.Drive?
        public let edgeDetection: GPIO.Line.Edge?
        public let eventClock: GPIO.Clock?
        public let lines: [GPIO.Line.Index]
        public let outputValue: GPIO.Line.Value?
        public let outputValues: [GPIO.Line.Value]?

        /// Creates a new configuration.
        ///
        /// - Parameters:
        ///   - activeLow: The lines use inverted logic, active low rather than high.
        ///   - bias: Lines can be unchanged, disabled, or for input, pulled up or down.
        ///   - debouncePeriod: The time duration for input debounce.
        ///   - direction: Lines can be unchanged, input, or output.
        ///   - drive: Lines can be driven in various ways.
        ///   - edgeDetection: Input lines can detect rising edges, falling edges, or both.
        ///   - eventClock: A variety of clocks can be used.
        ///   - lines: The line indices to configure.
        ///   - outputValue: Line output can be preconfigured to active or inactive.
        ///   - outputValues: A list of output values to match the requested line indices above. This must contain a value for every requested line. If provided, this overrides the previous output value parameter.
        ///
        public init(
            activeLow: Bool? = nil,
            bias: GPIO.Line.Bias? = nil,
            debouncePeriod: Duration? = nil,
            direction: GPIO.Line.Direction? = nil,
            drive: GPIO.Line.Drive? = nil,
            edgeDetection: GPIO.Line.Edge? = nil,
            eventClock: GPIO.Clock? = nil,
            lines: [GPIO.Line.Index],
            outputValue: GPIO.Line.Value? = nil,
            outputValues: [GPIO.Line.Value]? = nil)
        {
            self.activeLow = activeLow
            self.bias = bias
            self.debouncePeriod = debouncePeriod
            self.direction = direction
            self.drive = drive
            self.edgeDetection = edgeDetection
            self.eventClock = eventClock
            self.lines = lines
            self.outputValue = outputValue
            self.outputValues = outputValues
        }
    }
}

// MARK: - Thread Safe Swift Helper Types

extension GPIO {

    /// A pure Swift, thread safe representation of GPIO.Chip.Info
    ///
    public struct ChipInfo: Sendable {
        public let name: String
        public let label: String
        public let lineCount: Int

        /// Creates a new structure to mirror a native libgpiod object.
        ///
        /// - Parameter native: the native libgpiod object
        ///
        public init(native: Chip.Info) {
            self.name = native.name
            self.label = native.label
            self.lineCount = native.lineCount
        }
    }

    /// A pure Swift, thread safe representation of GPIO.Event.Edge
    ///
    public struct EdgeEvent: Sendable {
        public let type: Event.Edge.EventType
        public let timestamp: Timestamp
        public let lineIndex: Line.Index
        public let globalSequenceNumber: UInt
        public let lineSequenceNumber: UInt

        /// Creates a new structure to mirror a native libgpiod object.
        ///
        /// - Parameter native: the native libgpiod object
        ///
        public init(native: Event.Edge) {
            self.type = native.type
            self.timestamp = native.timestamp
            self.lineIndex = native.lineIndex
            self.globalSequenceNumber = native.globalSequenceNumber
            self.lineSequenceNumber = native.lineSequenceNumber
        }
    }

    /// A pure Swift, thread safe representation of GPIO.Event.Info
    ///
    public struct InfoEvent: Sendable {
        public let type: Event.Info.EventType
        public let timestamp: Timestamp
        public let info: LineInfo

        /// Creates a new structure to mirror a native libgpiod object.
        ///
        /// - Parameter native: the native libgpiod object
        ///
        public init(native: Event.Info) {
            self.type = native.type
            self.timestamp = native.timestamp
            self.info = LineInfo(native: native.lineInfo)
        }
    }

    /// A pure Swift, thread safe representation of GPIO.Line.Info
    ///
    public struct LineInfo: Sendable {
        public let activeLow: Bool
        public let bias: Line.Bias
        public let clock: GPIO.Clock
        public let consumer: String?
        public let debouncePeriod: Duration
        public let direction: Line.Direction
        public let drive: Line.Drive
        public let edgeDetection: Line.Edge
        public let index: Line.Index
        public let isDebounced: Bool
        public let isUsed: Bool
        public let name: String

        /// Creates a new structure to mirror a native libgpiod object.
        ///
        /// - Parameter native: the native libgpiod object
        ///
        public init(native: Line.Info) {
            self.activeLow = native.activeLow
            self.bias = native.bias
            self.clock = native.clock
            self.consumer = native.consumer
            self.debouncePeriod = native.debouncePeriod
            self.direction = native.direction
            self.drive = native.drive
            self.edgeDetection = native.edgeDetection
            self.index = native.index
            self.isDebounced = native.isDebounced
            self.isUsed = native.isUsed
            self.name = native.name
        }
    }
}


// MARK: - Private Context Implementation

extension GPIO.Context {

    /// Get the current event buffer, lazily allocating one if necessary.
    ///
    private var buffer: GPIO.Event.Edge.Buffer {
        get throws {
            if let eventBuffer { return eventBuffer }
            let buffer = try GPIO.Event.Edge.Buffer(capacity: Int(eventBufferCapacity))
            eventBuffer = buffer
            return buffer
        }
    }

    /// Get the current line request, lazily building one if necessary.
    ///
    private var request: GPIO.Line.Request {
        get throws {
            if let lineRequest { return lineRequest }
            let requestConfiguration = try GPIO.Line.Request.Configuration(consumer: consumer, eventBufferSize: kernelEventBufferSize)
            let request = try GPIO.Line.Request(chip: chip, requestConfiguration: requestConfiguration, lineConfiguration: try lineConfiguration)
            lineRequest = request
            return request
        }
    }

    /// Get the current line request builder configuration.
    ///
    private var lineConfiguration: GPIO.Line.Configuration {
        get throws {
            guard !pendingLineConfiguration.isEmpty else { throw GPIO.Failure.requestConfigurationRequiresPendingLines }
            let result = try GPIO.Line.Configuration()
            for configuration in pendingLineConfiguration {
                try result.add(settings: configuration.settings, at: configuration.indices)
            }

            pendingLineConfiguration.removeAll()
            return result
        }
    }
}
