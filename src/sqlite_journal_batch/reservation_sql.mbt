///|
pub const SQLITE_READ_RESERVATION : String = "SELECT reserved_bytes, reserved_objects FROM main.actql_capacity WHERE namespace = ?1 AND reservation_key = ?2"

///|
pub const SQLITE_HAS_RESERVATION_IN_RANGE : String = "SELECT 1 FROM main.actql_capacity WHERE namespace = ?1 AND reservation_key >= ?2 AND reservation_key < ?3 LIMIT 1"

///|
pub const SQLITE_READ_CAPACITY_USAGE : String = "SELECT reservations, reserved_bytes, reserved_objects FROM main.actql_capacity_usage WHERE namespace = ?1"

///|
pub const SQLITE_READ_STORE_USAGE : String = "SELECT reservations, records, payload_bytes FROM main.actql_store_usage WHERE singleton = ?1"

///|
pub const SQLITE_INSERT_STORE_USAGE : String = "INSERT INTO main.actql_store_usage(singleton, reservations, records, payload_bytes) VALUES (?1, ?2, ?3, ?4)"

///|
pub const SQLITE_INSERT_RESERVATION : String = "INSERT INTO main.actql_capacity(namespace, reservation_key, reserved_bytes, reserved_objects) VALUES (?1, ?2, ?3, ?4)"

///|
pub const SQLITE_REPLACE_RESERVATION : String = "UPDATE main.actql_capacity SET reserved_bytes = ?5, reserved_objects = ?6 WHERE namespace = ?1 AND reservation_key = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4"

///|
pub const SQLITE_DELETE_RESERVATION : String = "DELETE FROM main.actql_capacity WHERE namespace = ?1 AND reservation_key = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4"

///|
pub const SQLITE_INSERT_CAPACITY_USAGE : String = "INSERT INTO main.actql_capacity_usage(namespace, reservations, reserved_bytes, reserved_objects) VALUES (?1, ?2, ?3, ?4)"

///|
pub const SQLITE_REPLACE_CAPACITY_USAGE : String = "UPDATE main.actql_capacity_usage SET reservations = ?5, reserved_bytes = ?6, reserved_objects = ?7 WHERE namespace = ?1 AND reservations = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4"

///|
pub const SQLITE_DELETE_CAPACITY_USAGE : String = "DELETE FROM main.actql_capacity_usage WHERE namespace = ?1 AND reservations = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4"

///|
pub const SQLITE_REPLACE_STORE_USAGE : String = "UPDATE main.actql_store_usage SET reservations = ?5, records = ?6, payload_bytes = ?7 WHERE singleton = ?1 AND reservations = ?2 AND records IS ?3 AND payload_bytes IS ?4"
