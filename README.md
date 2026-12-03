# purescript-credo

PureScript bindings for [Credo](https://github.com/openwallet-foundation/credo-ts) (`@credo-ts/*` 0.7.5),
focused on DIDComm AnonCreds issuance and verification with BC Wallet.

**Scope:** DIDComm AnonCreds *issuer* and *verifier* sides: agent setup, Indy ledgers (incl. BCovrin Test DID
self-registration), schema / credential definition setup, OOB invitations, connections, Issue Credential v1/v2,
Present Proof v1/v2. Not bound: holder flows, OpenID4VC, KMS, W3C/SD-JWT credentials, mediation, tenants.

Style follows the [rowtype-yoga](https://github.com/rowtype-yoga) bindings: opaque handles, `fooImpl` FFI +
typed wrappers, `Aff` via `js-promise-aff`, optional config via `Union` rows.

```purescript
agent <- liftEffect $ makeVerifierAgent
  { storeId: "verifier", storeKey: "secret", endpoints: [ "https://verifier.example" ], inboundPort: 9001
  , ledgers: [ { indyNamespace: "bcovrin:test", genesisTransactions, isProduction: false } ] }
initialize agent
{ proofExchange, invitationUrl } <- Proofs.createConnectionlessRequest V1Indy "https://verifier.example" request agent
-- render invitationUrl as a QR code, then:
outcome <- Proofs.waitForOutcome proofExchange.id agent -- Verified presentation | Rejected .. | Declined | ..
```

Proof-of-concept apps, both tested with BC Wallet:
[examples/issuer](examples/issuer) issues a credential and [examples/verifier](examples/verifier) requests a proof.
Progress: see [todo.org](todo.org).

## Layout

- `src/` — `credo` package (`Credo.*`), FFI in TypeScript (`*.ts` next to `*.purs`)
- `testkit/` — `credo-testkit`: plain-Credo issuer/holder + in-memory registry for tests
- `examples/issuer/`, `examples/verifier/` — PoC apps (`issuer`, `verifier` packages)
- `examples/web/` — shared server-rendered page layout (open-smolder), QR codes, test HTTP client
- `compile-fail/` — snippets that must *not* type-check (e.g. proof functions on an issuer agent)

## Development

Toolchain (node, [iris](https://github.com/purefunctor/purescript-iris)) is pinned in `mise.toml`. iris compiles, tests,
runs and formats, so CLI errors match the editor's. It reads `spago.yaml` and owns `spago.lock`: don't run standalone
`spago` in this repo, since spago 1.0.6 can't read iris's lockfile format and the two keep rewriting it.

```sh
mise install && npm install
mise run ffi        # tsc: type-check FFI against @credo-ts/* typings and emit the .js iris loads
mise run test           # library tests + issuer and verifier e2e
mise run compile-fail   # misuse is rejected by the type checker
mise run format
```

FFI is written in strict TypeScript; the generated `.js` is git-ignored. When `@credo-ts/*` is bumped, any change
to the APIs or types we use fails `mise run ffi` (first CI step) instead of failing at runtime.

Set `CREDO_LOG=1` to get Credo debug logs from the test fixture agents.
