///|
/// One descriptor-relative directory. The backend retains every acquisition
/// until its checked close, including a child whose open was refused. On
/// failure the backend returns any stream it can release and retains the
/// resources owed to the outer cleanup.
pub(all) struct ProjectDirectoryCursor {
  next : () -> BytesView? raise
  kind : (String) -> ProjectDirectoryEntryKind raise
  child : (String) -> ProjectDirectoryCursor raise
  file : async (String, String) -> Unit
  close : () -> Unit raise
  abort : () -> Unit
}

///|
pub(all) enum ProjectDirectoryEntryKind {
  Directory
  File
  Other
}

///|
pub(all) struct ProjectDirectoryWalkLimits {
  depth : Int32
  path_bytes : Int32
  entries : Int64
  files : Int64
  examined_bytes : Int64
}

///|
pub(all) suberror ProjectDirectoryWalkIssue {
  ProjectDirectoryDepthExceeded
  ProjectDirectoryEntryLimit
  ProjectDirectoryScanBytesLimit
  ProjectDirectoryFileLimit
  ProjectDirectorySelectionFailed
  InvalidProjectDirectoryPath
}

///|
/// The portable preimage for a metadata-versioned file. File identity and
/// descriptor generation are checked independently from this public version.
pub fn project_file_metadata_version_wire(
  size : Int64,
  modified_seconds : Int64,
  modified_nanos : Int64,
) -> Bytes {
  @utf8.encode(
    "{\"size\":\"\{size}\",\"modifiedSeconds\":\"\{modified_seconds}\",\"modifiedNanos\":\"\{modified_nanos}\"}",
  )
}

///|
pub async fn walk_project_directory(
  root : ProjectDirectoryCursor,
  limits : ProjectDirectoryWalkLimits,
  yield_entry : async () -> Unit,
  select_file~ : ((String) -> Result[Bool, Unit])? = None,
) -> Unit {
  guard limits.depth >= 0 else {
    (root.abort)()
    raise ProjectDirectoryDepthExceeded
  }
  let entries = Ref(limits.entries)
  let files = Ref(limits.files)
  let examined = Ref(limits.examined_bytes)
  async fn visit(
    cursor : ProjectDirectoryCursor,
    prefix : String,
    depth : Int32,
  ) {
    errdefer (cursor.abort)()
    while true {
      guard (cursor.next)() is Some(bytes) else { break }
      guard entries.val > 0L && !bytes.is_empty() else {
        raise ProjectDirectoryEntryLimit
      }
      entries.val -= 1L
      let extent = bytes.length().to_int64()
      guard extent <= examined.val else { raise ProjectDirectoryScanBytesLimit }
      examined.val -= extent
      let name = @utf8.decode(bytes) catch {
        _ => raise InvalidProjectDirectoryPath
      }
      guard name != "." &&
        name != ".." &&
        !name.contains("/") &&
        !name.contains("\u0000") else {
        raise InvalidProjectDirectoryPath
      }
      let relative = prefix + name
      let path_bytes = @utf8.encode(prefix).length() + bytes.length()
      guard path_bytes <= limits.path_bytes else {
        raise InvalidProjectDirectoryPath
      }
      if is_publication_store_owner_artifact(name) {
        continue
      }
      match (cursor.kind)(name) {
        Directory => {
          guard depth < limits.depth else {
            raise ProjectDirectoryDepthExceeded
          }
          visit((cursor.child)(name), relative + "/", depth + 1)
        }
        File => {
          // Every name consumes the scan budget. Only selected files
          // consume the response inventory and acquire an open descriptor.
          let selected = match select_file {
            None => true
            Some(select) =>
              match select(relative) {
                Ok(value) => value
                Err(_) => raise ProjectDirectorySelectionFailed
              }
          }
          if selected {
            guard files.val > 0L else { raise ProjectDirectoryFileLimit }
            files.val -= 1L
            (cursor.file)(name, relative)
          }
        }
        Other => ()
      }
      yield_entry()
    }
    (cursor.close)()
  }

  visit(root, "", 0)
}

///|
/// Owner database files are internal to a Publication Store, not user files.
pub fn is_publication_store_owner_artifact(name : String) -> Bool {
  let owner = ".actql-publication-owner.sqlite3"
  let journal = owner + "-journal"
  guard name.length() == owner.length() || name.length() == journal.length() else {
    return false
  }
  let folded = name.to_lower()
  folded == owner || folded == journal
}
