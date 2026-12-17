///|
// JavaScript uses its managed heap. There is no native extent mapping to
// acquire, transfer or close. MoonBit still owns the logical loan.
let native_domain_operations : &NativeDomainOperations? = None

///|
let native_read_operations : &NativeReadOperations? = None

///|
let native_root_control_operations : &NativeRootControlOperations? = None

///|
type CommandBackingPort

///|
let default_command_backing_port : CommandBackingPort? = None

///|
let native_backing_operations : &NativeBackingOperations? = None

///|
let native_region_operations : &NativeRegionOperations? = None
