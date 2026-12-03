-- | Proof-of-concept AnonCreds verifier: server-rendered pages (see `Verifier.View`) and a JSON API, in front of a
-- | Credo verifier agent. The app keeps no state of its own: a verification is a Credo proof exchange.
-- |
-- | Pages:
-- | - `GET /`                       start page
-- | - `POST /verifications`         form submit -> new connectionless request -> `303` to its page
-- | - `GET /verifications/:id`      QR code + status, reloading while pending; revealed data once verified
-- |
-- | JSON API (used by tests):
-- | - `POST /api/verifications`     -> `{ id, invitationUrl }`
-- | - `GET /api/verifications/:id`  `{ outcome: pending | verified | rejected | declined | abandoned, ... }`
module Verifier.App (Config, Running, start, stop) where

import Prelude

import Credo.Agent
  (AnonCredsRegistry, IndyNetwork, VerifierAgent, initialize, makeVerifierAgent, shutdown)
import Credo.AnonCreds.ProofRequest (ValidProofRequest, proofRequestName)
import Credo.DidComm.ProofState (proofStateToString)
import Credo.DidComm.Proofs (Outcome(..), ProofProtocol)
import Credo.DidComm.Proofs as Proofs
import Credo.Types (ProofExchangeId(..))
import Data.Maybe (Maybe(..), maybe)
import Data.Newtype (un)
import Data.Traversable (traverse)
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Effect.Class.Console as Console
import Foreign (Foreign)
import Foreign.Object as Object
import Verifier.View (homePage, notFoundPage, verificationPage)
import Web.Page (redirect, sendPage)
import Web.Qr as Qr
import Yoga.Fastify.Fastify
  (Fastify, FastifyReply, FastifyRequest, Host(..), Port(..), RouteURL(..), StatusCode(..))
import Yoga.Fastify.Fastify as F
import Yoga.JSON (write)

type Config =
  { httpPort :: Int
  , didcommPort :: Int
  -- | Public base URL that reaches `didcommPort` (e.g. an ngrok https URL). Used as DIDComm endpoint and invitation domain.
  , publicUrl :: String
  , ledgers :: Array IndyNetwork
  , registries :: Array AnonCredsRegistry
  , request :: ValidProofRequest
  , protocol :: ProofProtocol
  , storeKey :: String
  , inMemory :: Boolean
  }

type Running = { agent :: VerifierAgent, app :: Fastify, httpUrl :: String }

start :: Config -> Aff Running
start cfg = do
  agent <- liftEffect $ makeVerifierAgent
    { storeId: "purescript-credo-verifier"
    , storeKey: cfg.storeKey
    , endpoints: [ cfg.publicUrl ]
    , inboundPort: cfg.didcommPort
    , ledgers: cfg.ledgers
    , registries: cfg.registries
    , inMemory: cfg.inMemory
    }
  initialize agent
  _ <- liftEffect $ agent # Proofs.onStateChanged \{ proofExchange: p } ->
    Console.log $ "proof " <> un ProofExchangeId p.id <> ": " <> proofStateToString p.state
  app <- liftEffect $ F.fastify {}
  liftEffect do
    app # F.get (RouteURL "/") \_ reply ->
      sendPage 200 (homePage (proofRequestName cfg.request)) reply
    app # F.post (RouteURL "/verifications") \_ reply -> createVerification cfg agent >>= \p ->
      redirect ("/verifications/" <> un ProofExchangeId p.id) reply
    app # F.get (RouteURL "/verifications/:id") \req reply -> param "id" req >>= \id ->
      showVerification cfg agent id reply
    app # F.post (RouteURL "/api/verifications") \_ reply -> createVerification cfg agent >>= \p ->
      F.sendJson (write { id: p.id, invitationUrl: p.invitationUrl }) reply
    app # F.get (RouteURL "/api/verifications/:id") \req reply -> param "id" req >>= \id ->
      getVerificationJson agent id reply
  httpUrl <- F.listen { port: Port cfg.httpPort, host: Host "0.0.0.0" } app
  Console.log
    $ "verifier UI on "
    <> httpUrl
    <> ", DIDComm on :"
    <> show cfg.didcommPort
    <> " (public "
    <> cfg.publicUrl
    <> ")"
  pure { agent, app, httpUrl }

stop :: Running -> Aff Unit
stop r = F.close r.app *> shutdown r.agent

param :: String -> FastifyRequest -> Aff (Maybe String)
param key req = Object.lookup key <$> liftEffect (F.params req)

findExchange :: VerifierAgent -> Maybe String -> Aff (Maybe Proofs.ProofExchange)
findExchange agent = maybe (pure Nothing) \id -> Proofs.findById (ProofExchangeId id) agent

createVerification :: Config -> VerifierAgent -> Aff Proofs.ProofExchange
createVerification cfg agent = _.proofExchange
  <$> Proofs.createConnectionlessRequest cfg.protocol cfg.publicUrl cfg.request agent

showVerification :: Config -> VerifierAgent -> Maybe String -> FastifyReply -> Aff Unit
showVerification _ agent mid reply = findExchange agent mid >>= case _ of
  Nothing -> sendPage 404 notFoundPage reply
  Just p -> do
    outcome <- Proofs.outcomeFor p agent
    invitation <- p.invitationUrl # traverse \u -> Qr.toDataUrl u <#> { qr: _, url: u }
    sendPage 200 (verificationPage invitation outcome) reply

getVerificationJson :: VerifierAgent -> Maybe String -> FastifyReply -> Aff Unit
getVerificationJson agent mid reply = findExchange agent mid >>= case _ of
  Nothing -> do
    _ <- liftEffect $ F.status (StatusCode 404) reply
    F.sendJson (write { error: "not found" }) reply
  Just p -> Proofs.outcomeFor p agent >>= \o -> F.sendJson (outcomeJson o) reply

-- | Only `verified` carries revealed data.
outcomeJson :: Outcome -> Foreign
outcomeJson = case _ of
  Pending s -> write { outcome: "pending", state: proofStateToString s }
  Verified presentation -> write { outcome: "verified", presentation }
  Rejected reason -> write { outcome: "rejected", reason }
  Declined -> write { outcome: "declined" }
  Abandoned reason -> write { outcome: "abandoned", reason }
