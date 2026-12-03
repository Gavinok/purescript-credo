# PoC issuer

PureScript web app that issues an AnonCreds credential to a wallet (BC Wallet) over DIDComm.
Built on `credo` (this repo) + [yoga-fastify](https://github.com/rowtype-yoga/purescript-yoga-fastify).

```
browser ──HTTP :3010──▶ Issuer.App ──▶ Credo issuer agent ──▶ BCovrin Test (DID, schema, cred def)
                                              ▲
                     phone ──DIDComm :3011────┘ (via PUBLIC_URL)
```

On first start it self-registers an endorser DID on **BCovrin Test**, then writes the schema and credential
definition. All three are stored in the agent's Askar store and reused on later starts. With `IN_MEMORY=1` they
are created again on every start.

## Run

```sh
mise install && npm install
ngrok http 3011                                  # wallets must reach the DIDComm port
PUBLIC_URL=https://<id>.ngrok-free.app mise run issuerx
open http://localhost:3010
```

Fill in the attributes, press **Issue**, scan the QR code with BC Wallet, accept the offer. The page reloads
every 2 s while the offer is pending and shows `Issued ✔` when the wallet has stored the credential.

Pages are rendered on the server in PureScript (`src/Issuer/View.purs`, shared layout in `examples/web`); there is
no client-side JavaScript. The same flow is available as JSON under `/api` (`GET /api/schema`,
`POST /api/issuances`, `GET /api/issuances/:id`).

The QR code holds a short URL (`<PUBLIC_URL>/invitations/<id>`, served by the agent on the DIDComm port). It
points to an out-of-band invitation that both creates the connection and carries the credential offer, so one
scan does both. The app keeps no state of its own: an issuance is a Credo credential exchange, looked up by id.

Environment (see `src/Issuer/Main.purs`): `PUBLIC_URL`, `HTTP_PORT` (3010), `DIDCOMM_PORT` (3011), `ISSUER_SEED`,
`SCHEMA` (JSON `{ "name", "version", "attrNames" }`; default `PureScript Credo Demo` 1.0 with `given_names`,
`family_name`, `membership`), `CRED_DEF_TAG`, `PROTOCOL` (`v1-indy` default, `v2-indy`, `v2-anoncreds`),
`STORE_KEY`, `IN_MEMORY=1`.

Schemas are immutable on the ledger: to change attributes, also change `version`.

## Verify it with the verifier

Credentials issued here can be requested with the verifier example. Restrict on this issuer's credential
definition (printed at startup and shown on the page):

```json
{ "name": "Demo membership",
  "attributes": [{ "names": ["given_names", "membership"],
                   "restrictions": [{ "cred_def_id": "<did>:3:CL:<seq>:default" }] }],
  "predicates": [] }
```

Use the unqualified form `<did>:3:CL:<seq>:<tag>`, which is what wallets present for `v1-indy` credentials. For
`did:indy:bcovrin:test:ABC.../anoncreds/v0/CLAIM_DEF/123/default` that is `ABC...:3:CL:123:default`.
The verifier must include `bcovrin:test` in `LEDGERS` (it does by default).

## Tests

`mise run test` includes `test/Test/Issuer/Main.purs`: starts the app against an in-memory registry, drives the
HTTP API, and checks that a plain-Credo holder (`credo-testkit`) ends up holding the credential.

## BC Wallet manual check

1. BC Wallet: enable developer mode and select BCovrin Test.
2. `ngrok http 3011`, start with `PUBLIC_URL` set.
3. Issue → scan → accept in wallet → page shows `issued`; credential visible in wallet.
4. Decline in wallet → page shows `declined` or `abandoned`.
   Also confirm BC Wallet resolves the short invitation URL and processes the attached offer.
5. Request it with the verifier example (above) → `verified`.
