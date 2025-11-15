//
//  FileEventPoller.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

import Foundation


/// A helper for polling for input events for a system file descriptor.
///
public struct FileEventPoller {
    private var pollFileDescriptor: pollfd

    public enum Failure: Error {
        case pollFailed(detail: String)
    }

    public init(fileDescriptor: Int32) {
        self.pollFileDescriptor = pollfd(fd: fileDescriptor, events: Int16(POLLIN), revents: 0)
    }

    /// Wait for the next input event for the file descriptor.
    ///
    /// - Throws: Failure.pollFailed with the system error number (i.e., errno).
    ///
    /// - Note: This blocks the current thread when no events are available.
    ///
    public mutating func pollForEvents() throws {
        guard unsafe poll(&pollFileDescriptor, 1, -1) != -1 else {
            throw Failure.pollFailed(detail: unsafe strerror(errno).map { unsafe String(cString: $0) } ?? "")
        }
    }
}
