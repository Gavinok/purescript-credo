# PoC verifier

PureScript web app that asks a wallet (BC Wallet) for an AnonCreds proof over DIDComm and shows the result.
Built on `credo` (this repo) + [yoga-fastify](https://github.com/rowtype-yoga/purescript-yoga-fastify).

```
browser ──HTTP :3000──▶ Verifier.App ──▶ Credo agent ◀──DIDComm :3001── phone (via PUBLIC_URL)
```

## Run

```sh
mise install && npm install
ngrok http 3001                                  # wallets must reach the DIDComm port
PUBLIC_URL=https://<id>.ngrok-free.app mise run verifier
open http://localhost:3000
```

Environment (see `src/Verifier/Main.purs`): `PUBLIC_URL`, `HTTP_PORT` (3000), `DIDCOMM_PORT` (3001),
`LEDGERS` (default `bcovrin:test,candy:dev,candy:test,candy:prod`), `PROOF_REQUEST` (template JSON, e.g.
`proof-requests/bc-person-adult.json`; default asks for `given_names` + `family_name` from schema `Person`),
`PROTOCOL` (`v1-indy` default, `v2-indy`, `v2-anoncreds`), `STORE_KEY`, `IN_MEMORY=1`.

The `p_value` in `bc-person-adult.json` is a fixed date (19 years before 2026-12-02); update it as needed.

Pages are rendered on the server in PureScript (`src/Verifier/View.purs`, shared layout in `examples/web`); there
is no client-side JavaScript. The status page reloads every 2 s while waiting and lists the revealed attributes
once verified. JSON: `POST /api/verifications`, `GET /api/verifications/:id`.

## Tests

`mise run test` runs `test/Test/Verifier/Main.purs`: starts the app, drives the HTTP API, and answers with a
plain-Credo holder (`credo-testkit`) holding a legacy-Indy-id credential.

## BC Wallet manual acceptance (PoC success criterion)

Record wallet version, ledger, `PROTOCOL` and result for each run.

1. BC Wallet installed; holds a credential matching the template (BC Person, or one issued on BCovrin/CANdy test
   with a template that restricts on its `schema_name` / `cred_def_id`). For test ledgers enable developer mode
   and select the ledger in BC Wallet settings.
2. `ngrok http 3001`, start verifier with `PUBLIC_URL` set.
3. Open UI, **New verification**, scan QR with BC Wallet.
4. Share → UI shows `done ✔ verified` and revealed attributes. Repeat with `PROTOCOL=v2-indy` and `v2-anoncreds`.
5. Decline in wallet → UI shows `abandoned`/`declined`.
6. Predicate template (`bc-person-adult.json`) → predicate listed in result; holder under 19 cannot share.
