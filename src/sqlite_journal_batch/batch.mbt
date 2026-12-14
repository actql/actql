///|
pub const BATCH_SLOTS : Int32 = 32

///|
pub const EXACT_BINDINGS_PER_ROW : Int32 = 4

///|
pub fn exact_guard_blob_slots(count : Int32) -> Array[Int32] {
  Array::makei(count, index => (index + 1) * EXACT_BINDINGS_PER_ROW - 1)
}

///|
pub(all) struct Target {
  namespace_name : String
  key : String
  max_body_bytes : Int64
}

///|
pub(all) struct ExactRow {
  namespace_name : String
  key : String
  revision : Int64
  body : Bytes
}

///|
pub(all) struct Value {
  revision : Int64
  body : Bytes
}

///|
pub(all) enum RowIssue {
  BodyTooLarge
  InvalidRecord
}

///|
pub(all) enum BatchResult {
  Rows(Array[Result[Value?, RowIssue]])
  ResponseTooSmall(Int64)
  ExactRowsChanged
}

///|
fn write_slots(sql : StringBuilder, count : Int32, targets : Bool) -> Unit {
  if count == 0 {
    sql.write_string("SELECT NULL,NULL,NULL,NULL WHERE 0")
    return
  }
  sql.write_string("VALUES ")
  for i in 0..<count {
    if i != 0 {
      sql.write_char(',')
    }
    if targets {
      sql.write_string("(\{i},?,?,?)")
    } else {
      sql.write_string("(?,?,?,?)")
    }
  }
}

///|
let changed_guard_rows : String =
  #|SELECT 1 FROM guards g LEFT JOIN main.actql_records r
  #|ON r.namespace=g.ns AND r.record_key=g.k
  #|WHERE r.revision IS NOT g.rev OR typeof(r.revision)<>'integer'
  #|OR typeof(r.body)<>'blob' OR r.body IS NOT g.body

///|
/// Exact guards alone need only their original parameters. Begin with SELECT
/// so the physical port can admit this as a read without a write allowance.
pub fn select_exact_guards(count : Int32) -> String {
  if count == 1 {
    return "SELECT 1 FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = length(?4) AND body = ?4"
  }
  let sql = StringBuilder()
  sql.write_string("SELECT 1 WHERE NOT EXISTS (WITH guards(ns,k,rev,body) AS (")
  write_slots(sql, count, false)
  sql.write_string(") ")
  sql.write_string(changed_guard_rows)
  sql.write_char(')')
  sql.to_string()
}

///|
/// Keep matching, the ordered terminal prefix and response geometry in the
/// same SQLite snapshot. Only admitted BLOBs appear in the physical result.
pub fn select(targets : Int32, guards : Int32) -> String {
  let sql = StringBuilder()
  sql.write_string("WITH wanted(ord,ns,k,cap) AS (")
  write_slots(sql, targets, true)
  sql.write_string("),guards(ns,k,rev,body) AS (")
  write_slots(sql, guards, false)
  sql.write_string("),matched(ok) AS MATERIALIZED (SELECT NOT EXISTS (")
  sql.write_string(changed_guard_rows)
  let query =
    #|)),
    #|raw AS MATERIALIZED (SELECT w.ord,w.ns,w.k,w.cap,r.revision AS rev,
    #|length(r.body) AS extent,typeof(r.body) AS storage,typeof(r.revision) AS rev_storage,
    #|r.record_key IS NOT NULL AS present
    #|FROM wanted w LEFT JOIN main.actql_records r ON r.namespace=w.ns AND r.record_key=w.k),
    #|observed AS MATERIALIZED (SELECT raw.*, CASE
    #|WHEN NOT present THEN 1
    #|WHEN rev_storage<>'integer' OR rev<0 OR storage<>'blob' OR extent>2147483647 THEN 7
    #|WHEN extent>cap THEN 4 ELSE 0 END AS status FROM raw),
    #|terminal(ord) AS (SELECT min(ord) FROM observed WHERE status NOT IN (0,1)),
    #|prefix AS MATERIALIZED (SELECT o.* FROM observed o CROSS JOIN terminal t
    #|WHERE t.ord IS NULL OR o.ord<=t.ord),
    #|geometry(n) AS MATERIALIZED (SELECT ?+coalesce(sum(?+CASE WHEN status=0
    #|THEN extent+length(CAST(k AS BLOB)) ELSE 0 END),0) FROM prefix),
    #|admitted(ok,n) AS MATERIALIZED (SELECT matched.ok,geometry.n FROM matched CROSS JOIN geometry)
    #|SELECT a.ok,a.n,coalesce(p.ord,-1),p.status,p.rev,p.extent,
    #|CASE WHEN p.status=0 THEN r.body END
    #|FROM admitted a LEFT JOIN prefix p ON a.ok AND a.n<=?
    #|LEFT JOIN main.actql_records r ON p.status=0 AND r.namespace=p.ns AND r.record_key=p.k
    #|ORDER BY p.ord
  sql.write_string(query)
  sql.to_string()
}

///|
/// Read the columns from a single statement. The columns and body copy are
/// only observed while positioned on the row that supplied them.
pub fn[E] collect(
  targets : Array[Target],
  maximum : Int64,
  step : () -> Result[Bool, E],
  integer : (Int32) -> Int64?,
  body : () -> Bytes?,
  invalid : (String) -> E,
) -> Result[BatchResult, E] {
  match step() {
    Ok(true) => ()
    Ok(false) => return Err(invalid("missing original journal batch response"))
    Err(issue) => return Err(issue)
  }
  match integer(0) {
    Some(0L) => return Ok(ExactRowsChanged)
    Some(1L) => ()
    _ => return Err(invalid("invalid original journal batch guard response"))
  }
  guard integer(1) is Some(required) && required >= 0L else {
    return Err(invalid("invalid original journal batch extent"))
  }
  if required > maximum {
    return Ok(ResponseTooSmall(required))
  }
  let rows = []
  for i, target in targets {
    guard integer(2) == Some(i.to_int64()) else {
      return Err(invalid("unordered original journal batch response"))
    }
    match integer(3) {
      Some(0L) => {
        guard integer(5) is Some(size) &&
          integer(4) is Some(revision) &&
          size >= 0L &&
          size <= target.max_body_bytes &&
          revision >= 0L else {
          return Err(invalid("invalid original journal batch geometry"))
        }
        guard body() is Some(body) && body.length().to_int64() == size else {
          return Err(invalid("missing original journal batch body"))
        }
        rows.push(Ok(Some({ revision, body, })))
      }
      Some(1L) => rows.push(Ok(None))
      Some(4L) => {
        rows.push(Err(BodyTooLarge))
        break
      }
      Some(7L) => {
        rows.push(Err(InvalidRecord))
        break
      }
      _ => return Err(invalid("invalid original journal batch status"))
    }
    match step() {
      Ok(true) if i + 1 < targets.length() => ()
      Ok(false) if i + 1 == targets.length() => ()
      Ok(true) => return Err(invalid("extra original journal batch row"))
      Ok(false) => return Err(invalid("missing original journal batch row"))
      Err(issue) => return Err(issue)
    }
  }
  Ok(Rows(rows))
}
