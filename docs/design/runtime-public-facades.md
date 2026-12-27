# Runtime public facades

Public runtime entry points forward the values declared by their existing
TypeScript interfaces. Local observation exposes `createHostObservationConnection`
and `observationLimits`. Its internal projection, context and installation
helpers remain on the canonical module.

Each facade export is the canonical implementation's original function or
value. Canonical modules retain their private nominal associations, physical
adapters and lifecycle owners. Importing a facade adds no callback or
asynchronous boundary and does not allocate a Run, reserve capacity or grant
access.

The SDK exposes named Results through `Execution.result(name)`. The installed
Host owns authorization, the selected publication, delivery sequencing and
cleanup. The physical sink adapter reports the original write and finish replies
to that Host. The [Result description contract](result-description.md) defines
the metadata, authorization and retention boundaries.

Package export targets belong to the same package's file inventory. The typed
interfaces and runtime exports describe the same surface. Source-level facade
checks compare actual namespaces and original identities and preserve private
nominal refusal. Installed runtime tests verify physical behavior separately.
