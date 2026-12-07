///|
pub(all) enum Method {
  Get
  Post
  Put
  Patch
  Delete
}

///|
pub fn Method::name(self : Self) -> String {
  match self {
    Get => "GET"
    Post => "POST"
    Put => "PUT"
    Patch => "PATCH"
    Delete => "DELETE"
  }
}

///|
/// The Host binds the destination and lends the credential. Headers here
/// carry no secret and remain subject to the installed transport's policy.
pub(all) struct Request {
  operation : String
  verb : Method
  path : String
  headers : Array[(String, String)]
  response_headers : Array[String]
  body : Bytes
  max_request_bytes : Int32
  max_response_bytes : Int32
}

///|
pub(all) struct Response {
  accepted : Bool
  status : Int32
  headers : Array[(String, String)]
  body : Bytes
}

///|
/// The physical receiver supplies the identity of its original occurrence.
pub(all) struct Receipt {
  response : Response
  use_cid : String
}

///|
pub type Http[Cause] = async (Request, Int32) -> Result[Receipt, Cause] noraise
