-- | Proof-of-concept AnonCreds verifier: HTTP UI/API (Fastify) in front of a Credo agent.
-- |
-- | - `GET /`                   single page: create a request, show QR, poll result
-- | - `POST /verifications`     new connectionless proof request -> `{ id, invitationUrl, qr }`
-- | - `GET /verifications/:id`  `{ state, isVerified, errorMessage, presentation }`
module Verifier.App (Config, Running, start, stop) where

import Prelude

import Credo.Agent (AnonCredsRegistry, IndyNetwork, VerifierAgent, initialize, makeAgent, shutdown)
import Credo.AnonCreds.ProofRequest (ProofRequest)
import Credo.DidComm.Proofs (ProofProtocol)
import Credo.DidComm.Proofs as Proofs
import Credo.DidComm.State (proofStateToString)
import Credo.Types (ProofExchangeId(..), Url(..))
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Effect.Aff (Aff, attempt)
import Effect.Class (liftEffect)
import Effect.Class.Console as Console
import Foreign.Object as Object
import Verifier.Page (page)
import Verifier.Qr as Qr
import Yoga.Fastify.Fastify (Fastify, FastifyReply, Host(..), Port(..), RouteURL(..), StatusCode(..))
import Yoga.Fastify.Fastify as F
import Yoga.JSON (write)

type Config =
  { httpPort :: Int
  , didcommPort :: Int
  -- | Public base URL that reaches `didcommPort` (e.g. an ngrok https URL). Used as DIDComm endpoint and invitation domain.
  , publicUrl :: String
  , ledgers :: Array IndyNetwork
  , registries :: Array AnonCredsRegistry
  , request :: ProofRequest
  , protocol :: ProofProtocol
  , storeKey :: String
  , inMemory :: Boolean
  }

type Running = { agent :: VerifierAgent, app :: Fastify, httpUrl :: String }

start :: Config -> Aff Running
start cfg = do
  agent <- liftEffect $ makeAgent
    { storeId: "purescript-credo-verifier"
    , storeKey: cfg.storeKey
    , endpoints: [ cfg.publicUrl ]
    , inboundPort: cfg.didcommPort
    , ledgers: cfg.ledgers
    , registries: cfg.registries
    , inMemory: cfg.inMemory
    }
  initialize agent
  _ <- liftEffect $ Proofs.onStateChanged
    (\{ proofExchange: p } -> Console.log $ "proof " <> un ProofExchangeId p.id <> ": " <> proofStateToString p.state)
    agent
  app <- liftEffect $ F.fastify {}
  liftEffect do
    F.get (RouteURL "/") (\_ reply -> sendHtml page reply) app
    F.post (RouteURL "/verifications") (\_ reply -> createVerification cfg agent reply) app
    F.get (RouteURL "/verifications/:id")
      (\req reply -> liftEffect (F.params req) >>= \ps -> getVerification agent (Object.lookup "id" ps) reply)
      app
  httpUrl <- F.listen { port: Port cfg.httpPort, host: Host "0.0.0.0" } app
  Console.log $ "verifier UI on " <> httpUrl <> ", DIDComm on :" <> show cfg.didcommPort <> " (public " <> cfg.publicUrl
    <> ")"
  pure { agent, app, httpUrl }

stop :: Running -> Aff Unit
stop r = F.close r.app *> shutdown r.agent

sendHtml :: String -> FastifyReply -> Aff Unit
sendHtml html reply = do
  _ <- liftEffect $ F.header "content-type" "text/html; charset=utf-8" reply
  F.send (write html) reply

createVerification :: Config -> VerifierAgent -> FastifyReply -> Aff Unit
createVerification cfg agent reply = do
  { proofExchange, invitationUrl: Url url } <- Proofs.createConnectionlessRequest cfg.protocol cfg.publicUrl cfg.request
    agent
  qr <- Qr.toDataUrl url
  F.sendJson (write { id: proofExchange.id, invitationUrl: url, qr }) reply

getVerification :: VerifierAgent -> Maybe String -> FastifyReply -> Aff Unit
getVerification agent mid reply = case mid of
  Nothing -> notFound
  Just id -> attempt (Proofs.getById (ProofExchangeId id) agent) >>= case _ of
    Left _ -> notFound
    Right p -> do
      presentation <- Proofs.getPresentation p.id agent
      F.sendJson (write { state: p.state, isVerified: p.isVerified, errorMessage: p.errorMessage, presentation }) reply
  where
  notFound = do
    _ <- liftEffect $ F.status (StatusCode 404) reply
    F.sendJson (write { error: "not found" }) reply
