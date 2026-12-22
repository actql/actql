///|
priv suberror ProjectDirectoryTestReadFailed {
  ProjectDirectoryTestReadFailed
}

///|
fn project_directory_test_names(names : Array[Bytes]) -> () -> BytesView? raise {
  let index = Ref(0)
  () => {
    let name = names.get(index.val)
    index.val += 1
    name.map(bytes => bytes[:])
  }
}

///|
async test "project directory walk accounts for excluded names and returns cursors in order" {
  let reserved = b".ACTQL-PUBLICATION-OWNER.SQLITE3-JOURNAL"
  let leaf = "é".repeat(20)
  let leaf_bytes = @utf8.encode(leaf)
  let max_path = leaf_bytes.length() + 2
  let max_bytes = reserved.length().to_int64() + max_path.to_int64()
  let limits = {
    depth: 1,
    path_bytes: max_path,
    entries: 4L,
    files: 2L,
    examined_bytes: max_bytes,
  }
  for
    (boundary, policy) in [
      ("allowed", limits),
      ("invalid-depth", { ..limits, depth: -1, }),
      ("depth", { ..limits, depth: 0, }),
      ("entries", { ..limits, entries: 1L, }),
      ("bytes", { ..limits, examined_bytes: max_bytes - 2L, }),
      ("path", { ..limits, path_bytes: max_path - 1, }),
      ("files", { ..limits, files: 0L, }),
      ("read", limits),
    ] {
    let events : Array[String] = []
    let child : ProjectDirectoryCursor = {
      next: project_directory_test_names([leaf_bytes]),
      kind: name => {
        assert_eq(name, leaf)
        File
      },
      child: _ => abort("the child has no subdirectory"),
      file: (_, path) => {
        if boundary == "read" {
          raise ProjectDirectoryTestReadFailed
        }
        events.push(path)
      },
      close: () => events.push("close d"),
      abort: () => events.push("abort d"),
    }
    let root : ProjectDirectoryCursor = {
      next: project_directory_test_names([reserved, b"d", b"f"]),
      kind: name => {
        match name {
          "d" => Directory
          "f" => File
          _ => abort("the ownership journal must never be opened")
        }
      },
      child: name => {
        assert_eq(name, "d")
        child
      },
      file: (_, path) => events.push(path),
      close: () => events.push("close root"),
      abort: () => events.push("abort root"),
    }
    let outcome = try {
      walk_project_directory(root, policy, () => events.push("yield"))
      "allowed"
    } catch {
      ProjectDirectoryDepthExceeded =>
        if policy.depth < 0 {
          "invalid-depth"
        } else {
          "depth"
        }
      ProjectDirectoryEntryLimit => "entries"
      ProjectDirectoryScanBytesLimit => "bytes"
      InvalidProjectDirectoryPath => "path"
      ProjectDirectoryFileLimit => "files"
      ProjectDirectoryTestReadFailed => "read"
      _ => fail("unexpected project directory failure")
    }
    assert_eq(outcome, boundary)
    match boundary {
      "allowed" =>
        assert_eq(events, [
          "d/" + leaf,
          "yield",
          "close d",
          "yield",
          "f",
          "yield",
          "close root",
        ])
      "invalid-depth" | "depth" | "entries" => assert_eq(events, ["abort root"])
      _ => assert_eq(events, ["abort d", "abort root"])
    }
  }
}
