///|
pub(all) struct NodeProjectDirectoryCursor {
  next : () -> Bytes?
  kind : (String) -> String
  child : (String) -> NodeProjectDirectoryCursor
  file : (String, String) -> @js_async.Promise[Unit]
  close : () -> Unit
}

///|
pub(all) struct NodeProjectDirectoryWalkLimits {
  depth : Int32
  path_bytes : Int32
  entries : Double
  files : Double
  select_file : ((String) -> Result[Bool, Unit])?
  examined_bytes : Double
}

///|
priv suberror NodeProjectDirectoryFailure {
  NodeProjectDirectoryFailure(@node_journal.HostError)
}

///|
fn[T] node_project_directory_step(action : () -> T) -> T raise {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeProjectDirectoryFailure(cause)
  }
}

///|
async fn node_project_directory_wait(
  action : () -> @js_async.Promise[Unit],
) -> Unit {
  let unavailable = NodeProjectDirectoryFailure(
    @node_journal.coded_error("LocalFileOriginalChanged"),
  )
  match
    @node_journal.await_action(
      action,
      cause => NodeProjectDirectoryFailure(cause),
      unavailable,
    ) {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}

///|
fn node_project_directory_cursor(
  original : NodeProjectDirectoryCursor,
) -> @physical.ProjectDirectoryCursor {
  {
    next: () => {
      node_project_directory_step(original.next).map(bytes => bytes[:])
    },
    kind: name => {
      match node_project_directory_step(() => (original.kind)(name)) {
        "symlink" | "other" => @physical.Other
        "directory" => @physical.Directory
        "file" => @physical.File
        _ =>
          raise NodeProjectDirectoryFailure(
            @node_journal.coded_error("InvalidLocalFileEntryKind"),
          )
      }
    },
    child: name => {
      node_project_directory_cursor(
        node_project_directory_step(() => (original.child)(name)),
      )
    },
    file: (name, path) => {
      node_project_directory_wait(() => (original.file)(name, path))
    },
    // The reader owns these slots until its in-flight walk settles.
    abort: () => (),
    close: () => node_project_directory_step(original.close),
  }
}

///|
#export_name("clientWalkNodeProjectDirectory")
pub fn client_walk_node_project_directory(
  original : NodeProjectDirectoryCursor,
  limits : NodeProjectDirectoryWalkLimits,
  yield_entry : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Result[Unit, @node_journal.HostError]] {
  @js_async.Promise::from_async(() => {
    try {
      @physical.walk_project_directory(
        node_project_directory_cursor(original),
        {
          depth: limits.depth,
          path_bytes: limits.path_bytes,
          entries: limits.entries.to_int64(),
          files: limits.files.to_int64(),
          examined_bytes: limits.examined_bytes.to_int64(),
        },
        () => node_project_directory_wait(yield_entry),
        select_file=limits.select_file,
      )
      Ok(())
    } catch {
      NodeProjectDirectoryFailure(cause) => Err(cause)
      issue =>
        Err(
          @node_journal.coded_error(
            match issue {
              @physical.ProjectDirectoryDepthExceeded =>
                "LocalDirectoryDepthLimit"
              @physical.ProjectDirectoryEntryLimit => "LocalDirectoryEntryLimit"
              @physical.ProjectDirectoryScanBytesLimit =>
                "LocalFileListingScanBytesLimit"
              @physical.ProjectDirectoryFileLimit => "LocalFileCountLimit"
              @physical.ProjectDirectorySelectionFailed =>
                "LocalFileListingRefused"
              _ => "InvalidLocalFilePath"
            },
          ),
        )
    }
  })
}
