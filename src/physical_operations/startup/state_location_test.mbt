///|
test "state directory selection observes HOME only for the default Node root" {
  let mut paths = 0
  let mut homes = 0
  let resolve_path = path => {
    paths += 1
    path
  }
  let resolve_home = relative => {
    homes += 1
    if relative == ".local/share/actql" {
      "home"
    } else {
      "unexpected"
    }
  }
  inspect(
    @startup.node_state_location(
      Some("relative/root"),
      resolve_path,
      resolve_home,
    )
    is Some("relative/root"),
    content="true",
  )
  inspect(
    @startup.node_state_location(Some(""), resolve_path, resolve_home) is None,
    content="true",
  )
  inspect(paths, content="1")
  inspect(homes, content="0")
  inspect(
    @startup.node_state_location(None, resolve_path, resolve_home)
    is Some("home"),
    content="true",
  )
  inspect(paths, content="1")
  inspect(homes, content="1")
}

///|
test "Native state directory selection keeps the configured path and refusal codes" {
  inspect(
    @startup.native_state_location(None, Some("/home/alice"))
    is Ok(("/home/alice", ".actql-local")),
    content="true",
  )
  inspect(
    @startup.native_state_location(Some("/workspace/state"), None)
    is Ok(("/workspace", "state")),
    content="true",
  )
  inspect(
    @startup.native_state_location(Some("/state"), None) is Ok(("/", "state")),
    content="true",
  )
  inspect(
    @startup.native_state_location(
      Some("/workspace/../state"),
      Some("/home/alice"),
    )
    is Err(InvalidStateDirectory),
    content="true",
  )
  inspect(
    @startup.native_state_location(None, None) is Err(HomeUnavailable),
    content="true",
  )
}
