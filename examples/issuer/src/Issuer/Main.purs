-- | Environment:
-- | - `PUBLIC_URL`    public URL reaching `DIDCOMM_PORT` (required for phones; e.g. `ngrok http 3011`)
-- | - `HTTP_PORT`     UI/API port, default 3010
-- | - `DIDCOMM_PORT`  DIDComm inbound port, default 3011
-- | - `ISSUER_SEED`   32-char seed for the BCovrin Test DID; default: reuse the stored DID, else a random seed
-- | - `SCHEMA`        path to `{ "name", "version", "attrNames": [...] }`; default: PureScript Credo Demo 1.0.
-- |                   Changing attributes needs a new version (schemas are immutable on the ledger).
-- | - `CRED_DEF_TAG`  credential definition tag, default `default`
-- | - `PROTOCOL`      `v1-indy` (default) | `v2-indy` | `v2-anoncreds`
-- | - `STORE_KEY`     Askar store key, default `insecure-dev-key`; `IN_MEMORY=1` for a throwaway store
-- |                   (registers a new DID, schema and credential definition on every start)
module Issuer.Main (main) where

import Prelude

import Credo.AnonCreds.Issuer (Schema)
import Credo.DidComm.Credentials (CredentialProtocol(..))
import Credo.IndyVdr (KnownLedger(..), fetchLedger)
import Data.Either (either)
import Data.Int as Int
import Data.Maybe (Maybe(..), fromMaybe)
import Effect (Effect)
import Effect.Aff (launchAff_)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Issuer.App (IssuerDid(..), start)
import Node.Encoding (Encoding(..))
import Node.FS.Aff (readTextFile)
import Node.Process (lookupEnv)
import Yoga.JSON (readJSON)

defaultSchema :: Schema
defaultSchema =
  { name: "PureScript Credo Demo"
  , version: "1.0"
  , attrNames: [ "given_names", "family_name", "membership" ]
  }

main :: Effect Unit
main = launchAff_ do
  env <- liftEffect ado
    httpPort <- lookupEnv "HTTP_PORT"
    didcommPort <- lookupEnv "DIDCOMM_PORT"
    publicUrl <- lookupEnv "PUBLIC_URL"
    seed <- lookupEnv "ISSUER_SEED"
    schema <- lookupEnv "SCHEMA"
    tag <- lookupEnv "CRED_DEF_TAG"
    protocol <- lookupEnv "PROTOCOL"
    storeKey <- lookupEnv "STORE_KEY"
    inMemory <- lookupEnv "IN_MEMORY"
    in { httpPort, didcommPort, publicUrl, seed, schema, tag, protocol, storeKey, inMemory }
  let
    didcommPort = fromMaybe 3011 (env.didcommPort >>= Int.fromString)
  protocol <- liftEffect case fromMaybe "v1-indy" env.protocol of
    "v1-indy" -> pure V1Indy
    "v2-indy" -> pure V2Indy
    "v2-anoncreds" -> pure V2AnonCreds
    p -> throw ("unknown PROTOCOL " <> p)
  schema <- case env.schema of
    Nothing -> pure defaultSchema
    Just path -> readTextFile UTF8 path
      >>= readJSON
      >>> either (liftEffect <<< throw <<< append ("SCHEMA " <> path <> ": ") <<< show) pure
  ledger <- fetchLedger BCovrinTest
  void $ start
    { httpPort: fromMaybe 3010 (env.httpPort >>= Int.fromString)
    , didcommPort
    , publicUrl: fromMaybe ("http://localhost:" <> show didcommPort) env.publicUrl
    , ledgers: [ ledger ]
    , registries: []
    , issuerDid: Bcovrin { seed: env.seed }
    , schema
    , credDefTag: fromMaybe "default" env.tag
    , protocol
    , storeKey: fromMaybe "insecure-dev-key" env.storeKey
    , inMemory: env.inMemory == Just "1"
    }
