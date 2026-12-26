///|
/// A Host lends a single backend the Control and Run parts of admission.
/// The two names come from configuration, never from a stored Run.
pub(all) struct Profile {
  control : String
  run : String
}

///|
/// Only recovery of an interrupted first adoption can ask to restart an
/// empty catalog. A normal reopen cannot create a missing original.
pub(all) enum OpenMode {
  Fresh
  Existing
  RetryInitial
}

///|
pub type Connect = (String, OpenMode, Int64?) -> Result[
  (@sqlite.NativeLocalJournalConnection, Bool),
  @sqlite.NativeSqliteIssue,
]

///|
pub(all) struct Registration {
  name : String
  connect : Connect
}

///|
pub(all) enum SelectionIssue {
  EmptyBackendName
  DuplicateBackend
  UnknownBackend
  SplitAdmission
}

///|
pub struct Registry {
  priv backends : Map[String, Connect]
}

///|
/// Capture the explicitly installed implementations once. Selecting a name
/// does not interpret it as a path, import code or open a connection.
pub fn Registry::new(
  entries : Array[Registration],
) -> Result[Registry, SelectionIssue] {
  let backends : Map[String, Connect] = Map([])
  for entry in entries {
    guard !entry.name.is_empty() else { return Err(EmptyBackendName) }
    guard !backends.contains(entry.name) else { return Err(DuplicateBackend) }
    backends[entry.name] = entry.connect
  }
  Ok({ backends, })
}

///|
pub struct Backend {
  priv connect : Connect
}

///|
pub fn Registry::select(
  self : Registry,
  profile : Profile,
) -> Result[Backend, SelectionIssue] {
  // Issuance and the selected Run insert share one atomic write plan.
  guard profile.control == profile.run else { return Err(SplitAdmission) }
  guard self.backends.get(profile.control) is Some(connect) else {
    return Err(UnknownBackend)
  }
  Ok({ connect, })
}

///|
/// Select one connection for both Journal and publication Store operations.
/// The existing Host owns admission, authorization and returning the handle.
pub fn Backend::open(
  self : Backend,
  path : String,
  fresh : Bool,
  max_body_bytes : Int64,
  max_database_bytes? : Int64,
) -> Result[@sqlite.Database, @sqlite.NativeSqliteIssue] {
  let mode = if fresh { OpenMode::Fresh } else { Existing }
  (self.connect)(path, mode, max_database_bytes).map(pair => {
    @sqlite.use_pinned_local_journal(pair.0, max_body_bytes)
  })
}

///|
pub fn Backend::reopen_for_adoption(
  self : Backend,
  path : String,
  max_body_bytes : Int64,
) -> Result[(@sqlite.Database, Bool), @sqlite.NativeSqliteIssue] {
  (self.connect)(path, RetryInitial, None).map(pair => {
    (@sqlite.use_pinned_local_journal(pair.0, max_body_bytes), pair.1)
  })
}
