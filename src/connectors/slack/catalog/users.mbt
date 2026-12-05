///|
fn users_columns() -> Array[@list.Column] {
  [
    column("id", StringType, ["id"], nullable=false),
    column("name", StringType, ["name"]),
    // The top-level legacy real_name is not used as a profile fallback.
    column("real_name", StringType, ["profile", "real_name"]),
    column("display_name", StringType, ["profile", "display_name"]),
    column("email", StringType, ["profile", "email"]),
    column("tz", StringType, ["tz"]),
    column("is_bot", BooleanType, ["is_bot"]),
    column("deleted", BooleanType, ["deleted"]),
  ]
}
