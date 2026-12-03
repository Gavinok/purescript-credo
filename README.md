# purescript-credo

PureScript bindings for [Credo](https://github.com/openwallet-foundation/credo-ts) (`@credo-ts/*` 0.7.5),
focused on DIDComm AnonCreds verification (e.g. credentials held in BC Wallet).

Style follows the [rowtype-yoga](https://github.com/rowtype-yoga) bindings: opaque handles, `fooImpl` FFI +
typed wrappers, `Aff` via `js-promise-aff`, optional config via `Union` rows.

```purescript
agent <- liftEffect $ makeAgent
  { storeId: "verifier", storeKey: "secret", endpoints: [ "https://verifier.example" ], inboundPort: 9001
  , ledgers: [ { indyNamespace: "bcovrin:test", genesisTransactions, isProduction: false } ] }
initialize agent
{ proofExchange, invitationUrl } <- Proofs.createConnectionlessRequest V1Indy "https://verifier.example" request agent
-- render invitationUrl as a QR code, then:
p <- Proofs.waitForFinal proofExchange.id agent
pres <- Proofs.getPresentation p.id agent
```

Proof of concept app: [examples/verifier](examples/verifier) (BC Wallet verification web app).
Progress: see [todo.org](todo.org).

## Layout

- `src/` — `credo` package (`Credo.*`), FFI in TypeScript (`*.ts` next to `*.purs`)
- `testkit/` — `credo-testkit`: plain-Credo issuer/holder + in-memory registry for tests
- `examples/verifier/` — PoC verifier app (`verifier` package)

## Development

Toolchain (node, purs, spago, purs-tidy) is pinned in `mise.toml`.

```sh
mise install && npm install
mise run ffi        # tsc: type-check FFI against @credo-ts/* typings and emit the .js spago loads
mise run test-all   # library tests + verifier app e2e
mise run format
```

FFI is written in strict TypeScript; the generated `.js` is git-ignored. When `@credo-ts/*` is bumped, any change
to the APIs or types we use fails `mise run ffi` (first CI step) instead of failing at runtime.

Set `CREDO_LOG=1` to get Credo debug logs from the test fixture agents.
