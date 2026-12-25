# Snowflake key-pair material

The SQL API accepts an RS256 JWT with a 59-minute lifetime. The installed
Snowflake profile selects the provider account, user, private-key environment
and optional passphrase environment. The issuer uses the uppercase provider
account and user and the SHA-256 fingerprint of the public SPKI. The Site's
Ed25519 grant-signing key is an independent adopted original.

The common HTTP Source borrows the selected credential through the original
physical transport. Native uses the existing OpenSSL library and Node uses
its crypto port. The original acquisition holds one token until its
credential is returned. Material and token size must fit the selected secret
bound. Invalid or unavailable key material refuses before the provider send.

Provider requirements are documented in
[SQL API authentication](https://docs.snowflake.com/en/developer-guide/sql-api/authenticating)
and [key-pair authentication](https://docs.snowflake.com/en/user-guide/key-pair-auth).
