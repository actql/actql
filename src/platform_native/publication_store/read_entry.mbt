///|
/// The operation owner chooses how the Store Read is supplied. Consumers
/// receive the resulting Read and have no entry or return on that value.
struct NativePublicationReadEntry {
  enter : (
    Store,
    (NativePublicationRead) -> Result[Unit, NativePublicationStoreIssue],
  ) -> Result[Unit, NativePublicationStoreIssue]
  current : (Store) -> Result[Unit, NativePublicationStoreIssue]
}

///|
pub fn standalone_publication_read_entry() -> NativePublicationReadEntry {
  {
    enter: (store, run) => store.with_publication_read(run),
    current: Store::retained_data_current,
  }
}

///|
pub fn journal_publication_read_entry(
  database : @sqlite.Database,
  rows : @sqlite.NativeStoreRead,
) -> NativePublicationReadEntry {
  {
    enter: (store, run) => {
      guard rows.belongs_to(database) && store.uses_combined_publication() else {
        return Err(InvalidConfiguration)
      }
      store.with_journal_publication_read(rows, run)
    },
    current: store => store.journal_publication_current(database),
  }
}

///|
pub fn[T] NativePublicationReadEntry::with_read(
  self : Self,
  store : Store,
  run : (NativePublicationRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  let output = Ref(Err(InvalidConfiguration))
  (self.enter)(store, read => run(read).map(value => output.val = Ok(value))).bind(_ => {
      output.val
    },
  )
}

///|
pub fn NativePublicationReadEntry::retained_data_current(
  self : Self,
  store : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  (self.current)(store)
}
