# A Swift API for the Linux GPIO C library libgpiod v2.

For C language library documenation see: [libgpiod](https://libgpiod.readthedocs.io)

### License:
gpiod is provided under the MIT license. See the LICENSE file for more info.

### Linux preconditions:
Requires the package libgpiod-dev (note: this MUST be version 2, the version 1 API is incompatible)

### Examples:

Print the GPIO chip name using the C API:
``` swift
import Cgpiod

guard let chip = gpiod_chip_open("/dev/gpiochip0") else { return }
defer { gpiod_chip_close(chip) }

guard let chipInfo = gpiod_chip_get_info(chip) else { return }
defer { gpiod_chip_info_free(chipInfo) }

let chipName = String(cString: gpiod_chip_info_get_name(chipInfo))
print("chip name: \(chipName)")
```

Print the current values of a list of input lines using the C API:
``` swift
guard let chip = gpiod_chip_open("/dev/gpiochip0") else { return }
defer { gpiod_chip_close(chip) }

guard let lineSettings = gpiod_line_settings_new() else { return }
defer { gpiod_line_settings_free(lineSettings) }
guard gpiod_line_settings_set_direction(lineSettings, GPIOD_LINE_DIRECTION_INPUT) == 0 else { return }

guard let lineConfiguration = gpiod_line_config_new() else { return }
defer { gpiod_line_config_free(lineConfiguration) }
guard gpiod_line_config_add_line_settings(lineConfiguration, offsets, offsets.count, lineSettings) == 0 else { return }

guard let request = gpiod_chip_request_lines(chip, nil, lineConfiguration) else { return }
defer { gpiod_line_request_release(request) }

var values = [gpiod_line_value](repeating: GPIOD_LINE_VALUE_ERROR, count: offsets.count)
guard gpiod_line_request_get_values(request, &values) == 0 else { return }
print("line values: \(values)")
```

Print the GPIO chip name using the Swift API:
``` swift
import gpiod

let chip = try GPIO.Chip()
let chipInfo = try chip.info
print("chip name: \(chipInfo.name)")
```

Print the current values of a list of input lines using the Swift API:
``` swift
let chip = try GPIO.Chip()
let request = try chip.inputRequest(lines: lines)
let values = try request.values()
print("line values: \(values)")
```

It's clear, the Swift API provided by gpiod is much more concise than using the conventional C API directly.

Note that libgpiod is not thread safe. When working with multiple execution threads, proper thread hygiene must be provided to ensure chip instances and the objects derived from them are accessed safely. For example, this can be accomplished with GCD queues, mutexes, or semaphores. Alternately, GPIO.Context provides a thread safe isolation context for Swift Concurrency using an Actor. GPIO.Context isolates and manages a chip, a line request, and all the objects related to them.

GPIO.Context also provides variants of Swift Concurrency's AsyncStream, to easily receive GPIO change events asynchronously.

Here, a task monitors the values of a list of input lines as they change over time:
``` swift
let device = try await GPIO.Context(bias: .pullDown, direction: .input, edgeDetection: .both, lines: lines)
print("initial values: \(try await device.values())")

Task {
    let eventStream = await device.edgeEventStream()
    for try await event in eventStream {
        print("change on line \(event.lineIndex): \(event.type), time: \(event.timestamp.nanoseconds)")
    }
}
```
