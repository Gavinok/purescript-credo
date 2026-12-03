-- | Environment:
-- | - `PUBLIC_URL`     public URL reaching `DIDCOMM_PORT` (required for phones; e.g. `ngrok http 3001`)
-- | - `HTTP_PORT`      UI/API port, default 3000
-- | - `DIDCOMM_PORT`   DIDComm inbound port, default 3001
-- | - `LEDGERS`        comma-separated, default `bcovrin:test,candy:dev,candy:test,candy:prod`
-- | - `PROOF_REQUEST`  path to a template JSON (see `Verifier.Template`), default: BC Person name
-- | - `PROTOCOL`       `v1-indy` (default) | `v2-indy` | `v2-anoncreds`
-- | - `STORE_KEY`      Askar store key, default `insecure-dev-key`; `IN_MEMORY=1` for a throwaway store
module Verifier.Main (main) where

import Prelude

import Credo.DidComm.Proofs (ProofProtocol(..))
import Credo.IndyVdr (fetchLedger, knownLedgerFromString)
import Data.Either (either)
import Data.Int as Int
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.String (Pattern(..), split, trim)
import Data.Traversable (traverse)
import Effect (Effect)
import Effect.Aff (launchAff_)
import Effect.Aff.Class (liftAff)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Node.Encoding (Encoding(..))
import Node.FS.Aff (readTextFile)
import Node.Process (lookupEnv)
import Verifier.App (start)
import Verifier.Template (defaultTemplate, readTemplate, validRequest)

main :: Effect Unit
main = launchAff_ do
  env <- liftEffect ado
    httpPort <- lookupEnv "HTTP_PORT"
    didcommPort <- lookupEnv "DIDCOMM_PORT"
    publicUrl <- lookupEnv "PUBLIC_URL"
    ledgers <- lookupEnv "LEDGERS"
    template <- lookupEnv "PROOF_REQUEST"
    protocol <- lookupEnv "PROTOCOL"
    storeKey <- lookupEnv "STORE_KEY"
    inMemory <- lookupEnv "IN_MEMORY"
    in { httpPort, didcommPort, publicUrl, ledgers, template, protocol, storeKey, inMemory }
  let
    httpPort = fromMaybe 3000 (env.httpPort >>= Int.fromString)
    didcommPort = fromMaybe 3001 (env.didcommPort >>= Int.fromString)
  protocol <- liftEffect $ case fromMaybe "v1-indy" env.protocol of
    "v1-indy" -> pure V1Indy
    "v2-indy" -> pure V2Indy
    "v2-anoncreds" -> pure V2AnonCreds
    p -> throw $ "unknown PROTOCOL " <> p
  known <- liftEffect
    $ traverse (\n -> maybe (throw ("unknown ledger " <> n)) pure (knownLedgerFromString n))
    $ map trim
    $ (env.ledgers # fromMaybe "bcovrin:test,candy:dev,candy:test,candy:prod")
    # split (Pattern ",")
  ledgers <- liftAff $ traverse fetchLedger known
  template <- case env.template of
    Nothing -> pure defaultTemplate
    Just path -> readTextFile UTF8 path
      >>= readTemplate
      >>> either (liftEffect <<< throw <<< (append ("PROOF_REQUEST " <> path <> ": "))) pure
  request <- liftEffect $ either (throw <<< append "proof request: ") pure (validRequest template)
  void $ start
    { httpPort
    , didcommPort
    , publicUrl: fromMaybe ("http://localhost:" <> show didcommPort) env.publicUrl
    , ledgers
    , registries: []
    , request
    , protocol
    , storeKey: fromMaybe "insecure-dev-key" env.storeKey
    , inMemory: env.inMemory == Just "1"
    }
