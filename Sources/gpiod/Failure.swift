//
//  Failure.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

extension GPIO {

    // MARK: - Failure
    
    /// The type of all errors thrown by the gpiod module.
    ///
    public enum Failure: Error, Sendable {
        case chipOpenFailed(path: String)
        case chipGetInfoFailed(chip: String)

        case edgeEventFromBufferFailed(index: UInt)
        case edgeEventBufferFailed(capacity: Int)
        case edgeEventCopyFailed

        case eventStreamTimeout

        case lineConfigurationFailed
        case lineConfigurationGetSettingsFailed(line: Line.Index)

        case lineInfoCopyFailed
        case lineInfoFailed(chip: String, line: Line.Index)

        case lineSettingsFailed
        case lineSettingsBiasFailed(bias: Line.Bias)
        case lineSettingsCopyFailed
        case lineSettingsDirectionFailed(direction: Line.Direction)
        case lineSettingsDriveFailed(drive: Line.Drive)
        case lineSettingsEdgeDetectionFailed(edge: Line.Edge)
        case lineSettingsEventClockFailed(clock: GPIO.Clock)
        case lineSettingsOutputValueFailed(value: Line.Value)

        case lineGetValueFailed(error: Int32)
        case lineSetValueFailed(line: Line.Index)
        case lineSetValuesFailed

        case readEdgeEventsFailed
        case readInfoEventFailed

        case requestConfigurationFailed
        case requestDoesNotExist
        case requestLineFailed
        case requestConfigurationRequiresPendingLines

        case unknown(detail: String)

        case unwatchLineFailed(line: Line.Index)
    }
}


// MARK: - CustomStringConvertible

extension GPIO.Failure: CustomStringConvertible {

    public var description: String {
        switch self {
            case .chipOpenFailed(let path):
                return "Chip open failed for: \(path)"
            case .chipGetInfoFailed(let chip):
                return "Info failed for chip: \(chip)"
            case .edgeEventFromBufferFailed(let index):
                return "Edge event buffer event failed at index: \(index)"
            case .edgeEventBufferFailed(let capacity):
                return "Edge event creation failed for capacity: \(capacity)"
            case .edgeEventCopyFailed:
                return "Edge event copy failed"
            case .eventStreamTimeout:
                return "An event stream has timed out"
            case .lineConfigurationFailed:
                return "Line configuration creation failed"
            case .lineConfigurationGetSettingsFailed(let line):
                return "Line configuration get settings failed for line: \(line)"
            case .lineInfoCopyFailed:
                return "Line info copy failed"
            case .lineInfoFailed(chip: let chip, let line):
                return "Line info failed for chip: \(chip), line: \(line)"
            case .lineSettingsFailed:
                return "Line settings creation failed"
            case .lineSettingsBiasFailed(let bias):
                return "Set line settings failed for bias: \(bias)"
            case .lineSettingsCopyFailed:
                return "Line settings copy failed"
            case .lineSettingsDirectionFailed(let direction):
                return "Set line settings failed for direction: \(direction)"
            case .lineSettingsDriveFailed(let drive):
                return "Set line settings failed for drive: \(drive)"
            case .lineSettingsEdgeDetectionFailed(let edge):
                return "Set line settings failed for edge detection: \(edge)"
            case .lineSettingsEventClockFailed(let clock):
                return "Set line settings failed for clock: \(clock)"
            case .lineSettingsOutputValueFailed(let value):
                return "Set line settings failed for output value: \(value)"
            case .lineGetValueFailed(let error):
                return "Get line value failed with error: \(error)"
            case .lineSetValueFailed(let line):
                return "Set line value failed at line: \(line)"
            case .lineSetValuesFailed:
                return "Set line values failed"
            case .readEdgeEventsFailed:
                return "Read edge events failed"
            case .readInfoEventFailed:
                return "Read info event failed"
            case .requestConfigurationFailed:
                return "Request configuration creation failed"
            case .requestDoesNotExist:
                return "Request does not exist"
            case .requestLineFailed:
                return "Request line creation failed"
            case .requestConfigurationRequiresPendingLines:
                return "Request configuration requires pending lines"
            case .unknown(let detail):
                return detail
            case .unwatchLineFailed(let line):
                return "Unwatch line info failed for line: \(line)"
        }
    }
}
