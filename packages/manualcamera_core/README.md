# manualcamera_core

Pure Dart logic of the Manual Camera app: device capability parsing, clamping of
manual values to the reported ranges, shutter and ISO stops, colour temperature
to white balance gains, histogram, focus peaking, level tilt and the
compatibility table.

`capturePlan` is the only source of values sent to the camera. A control the
device did not report is left out, and every number is limited to the reported
range.

Run the tests with `dart test`.
