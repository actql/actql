///|
#cfg(target="js")
priv struct JournalCloseFixture {
  restore : () -> Unit
  original_open : () -> Bool
  physical_attempts : () -> Int32
}

///|
#cfg(target="js")
extern "js" fn refuse_journal_close(
  path : String,
  consumed : Bool,
  fixture : (() -> Unit, () -> Bool, () -> Int32) -> JournalCloseFixture,
) -> JournalCloseFixture =
  #| (path, consumed, fixture) => {
  #|   const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|   const selected = process.getBuiltinModule('node:fs').realpathSync(path);
  #|   const descriptor = Object.getOwnPropertyDescriptor(DatabaseSync.prototype, 'close');
  #|   const close = descriptor.value;
  #|   let original, calls = 0;
  #|   Object.defineProperty(DatabaseSync.prototype, 'close', {...descriptor, value() {
  #|     if (this.isOpen && this.location() === selected) {
  #|       if (original !== undefined && original !== this) throw new Error('Wrong Journal receiver');
  #|       original = this;
  #|       if (++calls === 1) {
  #|         if (consumed) close.call(this);
  #|         throw new Error('Original Journal close unconfirmed');
  #|       }
  #|     }
  #|     return close.call(this);
  #|   }});
  #|   return fixture(() => {
  #|     Object.defineProperty(DatabaseSync.prototype, 'close', descriptor);
  #|     if (original?.isOpen) close.call(original);
  #|   }, () => original?.isOpen === true, () => calls);
  #| }

///|
#cfg(target="js")
test "the pinned Journal reports a refused close and retries its original open connection" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let journal = open_host_journal(path, true, 65536L).unwrap()
  let fault = refuse_journal_close(path, false, (
    restore,
    original_open,
    physical_attempts,
  ) => { restore, original_open, physical_attempts, })
  defer (fault.restore)()
  assert_true(
    journal.close_checked()
    is Err(Physical("Original Journal close unconfirmed")),
  )
  assert_true((fault.original_open)())
  assert_eq((fault.physical_attempts)(), 1)
  journal.close_checked().unwrap()
  assert_false((fault.original_open)())
  journal.close_checked().unwrap()
  assert_eq((fault.physical_attempts)(), 2)
}

///|
#cfg(target="js")
test "the pinned Journal confirms a consumed close on retry without closing twice" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let journal = open_host_journal(path, true, 65536L).unwrap()
  let fault = refuse_journal_close(path, true, (
    restore,
    original_open,
    physical_attempts,
  ) => { restore, original_open, physical_attempts, })
  defer (fault.restore)()
  assert_true(
    journal.close_checked()
    is Err(Physical("Original Journal close unconfirmed")),
  )
  assert_false((fault.original_open)())
  journal.close_checked().unwrap()
  journal.close_checked().unwrap()
  assert_eq((fault.physical_attempts)(), 1)
}
