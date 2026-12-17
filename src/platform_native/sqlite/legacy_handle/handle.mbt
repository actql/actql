///|
/// The existing SQLite provider's opaque C holder. Native opens and closes
/// it, and the physical adapters may only borrow it through the existing
/// Journal or Store Database. The pinned Journal has no such handle.
pub type LegacyDatabase
