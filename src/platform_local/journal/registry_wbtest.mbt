///|
test "registration refuses missing, duplicate and split choices before any open" {
  let calls = Ref(0)
  let connect : Connect = (_, _, _) => {
    calls.val += 1
    Err(Busy)
  }
  let sqlite : Registration = { name: "sqlite", connect, }
  let memory : Registration = { name: "memory", connect, }
  assert_true(Registry::new([sqlite, sqlite]) is Err(DuplicateBackend))
  assert_true(Registry::new([{ name: "", connect, }]) is Err(EmptyBackendName))
  let registry = Registry::new([sqlite, memory]).unwrap()
  assert_true(
    registry.select({ control: "sqlite", run: "memory", })
    is Err(SplitAdmission),
  )
  for name in ["", "SQLite", "./sqlite", "missing"] {
    assert_true(
      registry.select({ control: name, run: name, }) is Err(UnknownBackend),
    )
  }
  assert_eq(calls.val, 0)
}

///|
test "the selected backend receives the original open mode and never falls back" {
  let calls = []
  let entries : Array[Registration] = [
    {
      name: "primary",
      connect: (path, mode, cap) => {
        calls.push((path, mode, cap))
        Err(Busy)
      },
    },
    { name: "other", connect: (_, _, _) => abort("unexpected backend"), },
  ]
  let registry = Registry::new(entries).unwrap()
  entries.clear()
  let selected = registry
    .select({ control: "primary", run: "primary", })
    .unwrap()
  assert_true(selected.open("root", true, 4096L) is Err(Busy))
  assert_true(
    selected.open("root", false, 4096L, max_database_bytes=931L) is Err(Busy),
  )
  assert_true(selected.reopen_for_adoption("root", 4096L) is Err(Busy))
  assert_true(
    calls
    is [
      ("root", Fresh, None),
      ("root", Existing, Some(931L)),
      ("root", RetryInitial, None),
    ],
  )
}
