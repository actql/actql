///|
#cfg(target="js")
test "first Journal funds each retained adoption original by its own extent" {
  for
    (environment_bytes, inventory_bytes) in [
      (3969549, 65536),
      (65536, 169168),
      (3969549, 169168),
    ] {
    let (path, sources, originals) = funded_adoption_settings_fixture(
      environment_bytes~,
      inventory_bytes~,
    )
    let extents : Array[(String, Int64)] = []
    let registration = @local_journal.registration()
    let open_journal = (filename, fresh, limit) => {
      guard fresh else { return Err(@sqlite.Collision) }
      (registration.connect)(filename, @local_backend.Fresh, None).map(pair => {
        let connection = pair.0
        @sqlite.use_pinned_local_journal(
          {
            ..connection,
            mutate_record: (mutation, target, body, extent) => {
              if target.namespace_name == "client_local_settings" &&
                (
                  target.key == "file:environment.json" ||
                  target.key == "file:source-installation.json"
                ) {
                extents.push((target.key, extent))
              }
              (connection.mutate_record)(mutation, target, body, extent)
            },
          },
          limit,
        )
      })
    }
    with_funded_adoption_settings(
      path,
      sources,
      true,
      (journal, issue) => {
        check_funded_adoption_settings_read(journal, issue, originals)
      },
      open_journal~,
    )
    let ordinary_limit = @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
    assert_eq(
      extents,
      originals.map(file => {
        let (name, body) = file
        ("file:" + name, Int64::max(ordinary_limit, body.length().to_int64()))
      }),
    )
    with_funded_adoption_settings(path, sources, false, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, originals)
    })
  }
}
