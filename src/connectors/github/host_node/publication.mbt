///|
priv struct PublicationTarget {
  api_origin : String
  owner : String
  repo : String
  connector_id : String
}

///|
priv struct PublicationExchange {
  accepted : Bool
  status : Int32
  body : Bytes
  nonce : String
}

///|
priv enum PublicationAuthorization {
  Dispatch(OriginalDecision)
  Refuse
}

///|
priv suberror PublicationFailure {
  AuthorizationDenied
  RepositoryUnavailable
  RepositoryUnverified
  BindingChanged
  InvalidPublication
  InvalidPublicationText
  PublicationEncodingFailure(@encode.EncodeFailure)
  MissingPublication(@journal.HostError)
  HostFailure(@journal.HostError)
  PortWithoutOutcome
}

///|
let publication_version = @catalog.installed_repository_publication_version

///|
let publication_limit : Int32 = 1024 * 1024

///|
fn observed_repository(
  exchange : PublicationExchange,
  max_bytes : Int32,
  name : String,
) -> @catalog.GraphqlRepository raise PublicationFailure {
  if !exchange.accepted || exchange.status != 200 {
    raise RepositoryUnavailable
  }
  match
    @catalog.project_repository_response(exchange.body, {
      max_bytes,
      max_nodes: 20000,
      max_depth: 32,
      max_rows: 1,
    }) {
    Ok(repository) if repository.name_with_owner == name => repository
    Ok(_) => raise BindingChanged
    Err(RepositoryUnavailable) => raise RepositoryUnavailable
    Err(
      InvalidResponse
      | RateLimited
      | Errors(_)
      | SubjectUnavailable
      | ForeignSubject
      | WrongType(_)
      | ForeignRepository
      | IdRepresentationChanged
      | BindingChanged
      | MissingCursor
      | BudgetExceeded
      | Row(_),
    ) => raise RepositoryUnverified
  }
}

///|
async fn publish_repository(
  target : PublicationTarget,
  catalog_cid : String,
  ports : PublicationPorts,
) -> PublicationOutput raise PublicationFailure {
  let authorization = await_publication((done, refused) => {
    ports.authorize(
      "actql-github-publication-read/0.1",
      target.owner,
      target.repo,
      (action, original) => {
        done(if action == "dispatch" { Dispatch(original) } else { Refuse })
      },
      refused,
    )
  })
  guard authorization is Dispatch(decision) else { raise AuthorizationDenied }
  let max_bytes = 1_000_000
  let headers = FixedArray::from_array(
    @catalog.request_headers().map(pair => {
      FixedArray::from_array([pair.0, pair.1])
    }),
  )
  let exchange = await_publication((done, refused) => {
    ports.send(
      decision,
      @catalog.repository_request(target.owner, target.repo),
      headers,
      16_384,
      max_bytes,
      (accepted, status, body, nonce) => {
        done({ accepted, status, body, nonce, })
      },
      refused,
    )
  })
  let repository = observed_repository(
    exchange,
    max_bytes,
    "\{target.owner}/\{target.repo}",
  )
  let bytes = publication_bytes(target, catalog_cid, repository)
  await_publication((done, refused) => {
    ports.save(bytes, exchange.nonce, done, refused)
  })
  published_repository(target, catalog_cid, repository)
}

///|
/// Authorize and send one lookup, publish its binding, then close the same Site.
#export_name("githubPublishRepository")
pub fn github_publish_repository(
  api_origin : String,
  owner : String,
  repo : String,
  catalog_cid : String,
  connector_id : String,
  ports : PublicationPorts,
) -> @js_async.Promise[PublicationOutput] {
  @js_async.Promise::from_async(() => {
    let outcome = Ok(
      publish_repository(
        { api_origin, owner, repo, connector_id, },
        catalog_cid,
        ports,
      ),
    ) catch {
      failure => Err(failure)
    }
    await_publication((done, refused) => ports.close(done, refused)) catch {
      close_failure => {
        let close = publication_error_value(close_failure)
        let primary = match outcome {
          Ok(_) => close
          Err(failure) => {
            let cause = publication_error_value(failure)
            if is_nullish_cause(cause) {
              close
            } else {
              cause
            }
          }
        }
        // Retain the original Site for later cleanup without replaying its lookup or write.
        let retained = await_publication((done, refused) => {
          ports.retain(primary, done, refused)
        }) catch {
          failure => return reject_publication(publication_error_value(failure))
        }
        return reject_publication(retained)
      }
    }
    match outcome {
      Ok(document) => document
      Err(failure) => reject_publication(publication_error_value(failure))
    }
  })
}

///|
#export_name("githubReadRepositoryPublication")
pub fn github_read_repository_publication(
  path : String,
  api_origin : String,
  owner : String,
  repo : String,
  connector_id : String,
  read : PublicationRead,
) -> @js_async.Promise[PublicationOutput] {
  @js_async.Promise::from_async(() => {
    let result = await_publication((done, refused) => {
      read_publication_original(
        read,
        path,
        publication_limit,
        wire => {
          let outcome = Ok(
            decode_publication(wire, { api_origin, owner, repo, connector_id, }),
          ) catch {
            failure => Err(failure)
          }
          { outcome, }
        },
        done,
        refused,
      )
    }) catch {
      HostFailure(cause) =>
        return reject_publication(
          publication_error_value(MissingPublication(cause)),
        )
      failure => return reject_publication(publication_error_value(failure))
    }
    match result.outcome {
      Ok(document) => document
      Err(failure) => reject_publication(publication_error_value(failure))
    }
  })
}
