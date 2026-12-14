///|
pub(all) enum RestAuth {
  Bearer
  KintoneApiToken
}

///|
pub fn RestAuth::header(self : Self) -> (String, String) {
  match self {
    Bearer => ("authorization", "Bearer ")
    KintoneApiToken => ("x-cybozu-api-token", "")
  }
}
