///|
pub using @fixture {type Case}

///|
pub fn issues() -> Case {
  @github.acquisition()
}

///|
pub fn jobs() -> Case {
  @bigquery.acquisition()
}

///|
pub fn statements() -> Case {
  @snowflake.acquisition()
}

///|
pub fn objects() -> Case {
  @gcs.acquisition()
}

///|
pub fn grid() -> Case {
  @sheets.acquisition()
}

///|
pub fn records() -> Case {
  @salesforce.acquisition()
}
