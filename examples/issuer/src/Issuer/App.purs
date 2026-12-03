-- | Proof-of-concept AnonCreds issuer: server-rendered pages (see `Issuer.View`) and a JSON API, in front of a
-- | Credo issuer agent.
-- |
-- | Pages:
-- | - `GET /`                   form with one field per schema attribute
-- | - `POST /issuances`         form submit -> `303` to the issuance page
-- | - `GET /issuances/:id`      QR code + status, reloading while pending
-- |
-- | JSON API (used by tests):
-- | - `GET /api/schema`         `{ name, version, attrNames, credentialDefinitionId }`
-- | - `POST /api/issuances`     `{ attributes }` -> `{ id, invitationUrl }`
-- | - `GET /api/issuances/:id`  `{ stage: pending | issued | declined | abandoned, ... }`
-- |
-- | The app keeps no state of its own: an issuance is a Credo credential exchange, looked up by id.
module Issuer.App (Config, IssuerDid(..), Running, start, stop) where

import Prelude

import Credo.Agent
  ( AnonCredsRegistry
  , IndyNetwork
  , IssuerAgent
  , initialize
  , makeIssuerAgent
  , shortInvitationUrl
  , shutdown
  )
import Credo.AnonCreds.Issuer
  ( RegistrationError
  , Schema
  , createdDids
  , ensureCredentialDefinition
  , ensureSchema
  , importIndyDid
  , randomSeed
  )
import Credo.DidComm.CredentialState (credentialStateToString)
import Credo.DidComm.Credentials (CredentialProtocol, Outcome(..))
import Credo.DidComm.Credentials as Credentials
import Credo.IndyVdr (registerBcovrinDid)
import Credo.Types (CredDefId, CredentialExchangeId(..), Did(..))
import Data.Array (find, sort)
import Data.Either (Either(..), either, hush)
import Data.Maybe (Maybe(..), maybe)
import Data.Newtype (un)
import Data.String (Pattern(..), contains, joinWith)
import Data.Traversable (traverse)
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Effect.Class.Console as Console
import Effect.Exception (throw)
import Foreign (Foreign)
import Foreign.Object (Object)
import Foreign.Object as Object
import Issuer.View (FormState, formPage, issuancePage, notFoundPage)
import Web.Page (redirect, sendPage)
import Web.Qr as Qr
import Yoga.Fastify.Fastify
  (Fastify, FastifyReply, FastifyRequest, Host(..), Port(..), RouteURL(..), StatusCode(..))
import Yoga.Fastify.Fastify as F
import Yoga.JSON (read, write)

-- | Where the issuer DID comes from.
data IssuerDid
  -- | Use this DID as-is. Fine for registries that don't check DID ownership (tests).
  = UseDid Did
  -- | Reuse a BCovrin Test DID from the store; otherwise register one (from `seed`, or a random seed) and import it.
  | Bcovrin { seed :: Maybe String }

type Config =
  { httpPort :: Int
  , didcommPort :: Int
  -- | Public base URL that reaches `didcommPort` (e.g. an ngrok https URL).
  , publicUrl :: String
  , ledgers :: Array IndyNetwork
  , registries :: Array AnonCredsRegistry
  , issuerDid :: IssuerDid
  , schema :: Schema
  , credDefTag :: String
  , protocol :: CredentialProtocol
  , storeKey :: String
  , inMemory :: Boolean
  }

type Env = { cfg :: Config, agent :: IssuerAgent, credDefId :: CredDefId }

type Running = { agent :: IssuerAgent, app :: Fastify, httpUrl :: String, credDefId :: CredDefId }

start :: Config -> Aff Running
start cfg = do
  agent <- liftEffect $ makeIssuerAgent
    { storeId: "purescript-credo-issuer"
    , storeKey: cfg.storeKey
    , endpoints: [ cfg.publicUrl ]
    , inboundPort: cfg.didcommPort
    , ledgers: cfg.ledgers
    , registries: cfg.registries
    , inMemory: cfg.inMemory
    }
  agent # initialize
  did <- agent # issuerDid cfg.issuerDid
  schemaId <- agent # ensureSchema did cfg.schema >>= orFail "schema"
  credDefId <- agent
    # ensureCredentialDefinition did schemaId cfg.credDefTag
    >>= orFail "credential definition"
  Console.log $ "issuer " <> un Did did <> "\n  credential definition " <> show credDefId
  let
    env = { cfg, agent, credDefId }
  app <- liftEffect $ F.fastify {}
  liftEffect do
    app # F.get (RouteURL "/") \_ reply ->
      sendPage 200 (formPage cfg.schema credDefId emptyForm) reply
    app # F.post (RouteURL "/issuances") (submitForm env)
    app # F.get (RouteURL "/issuances/:id") \req reply -> param "id" req >>= \id ->
      showIssuance env id reply
    app # F.get (RouteURL "/api/schema") \_ reply ->
      F.sendJson (schemaJson cfg.schema credDefId) reply
    app # F.post (RouteURL "/api/issuances") (createIssuanceJson env)
    app # F.get (RouteURL "/api/issuances/:id") \req reply -> param "id" req >>= \id ->
      getIssuanceJson env id reply
  httpUrl <- F.listen { port: Port cfg.httpPort, host: Host "0.0.0.0" } app
  Console.log
    $ "issuer UI on "
    <> httpUrl
    <> ", DIDComm on :"
    <> show cfg.didcommPort
    <> " (public "
    <> cfg.publicUrl
    <> ")"
  pure { agent, app, httpUrl, credDefId }
  where
  -- Startup is the edge: a registration that did not finish is fatal here.
  orFail :: forall a. String -> Either RegistrationError a -> Aff a
  orFail what = pure # either \e -> liftEffect $ throw $ what <> " registration: " <> show e

schemaJson :: Schema -> CredDefId -> Foreign
schemaJson s credentialDefinitionId =
  write { name: s.name, version: s.version, attrNames: s.attrNames, credentialDefinitionId }

stop :: Running -> Aff Unit
stop r = F.close r.app *> shutdown r.agent

issuerDid :: IssuerDid -> IssuerAgent -> Aff Did
issuerDid source agent = case source of
  UseDid d -> pure d
  Bcovrin { seed } -> do
    existing <-
      find (contains (Pattern "did:indy:bcovrin:test:") <<< un Did) <$> (agent # createdDids "indy")
    case existing of
      Just d -> pure d
      Nothing -> do
        s <- maybe (liftEffect randomSeed) pure seed
        did <- registerBcovrinDid { seed: s, alias: "purescript-credo issuer" }
        importIndyDid { did, seed: s } agent
        Console.log $ "registered " <> un Did did <> " on BCovrin Test (seed " <> s <> ")"
        pure did

param :: String -> FastifyRequest -> Aff (Maybe String)
param key req = Object.lookup key <$> liftEffect (F.params req)

emptyForm :: FormState
emptyForm = { values: Object.empty, error: Nothing }

sendStatus :: Int -> Foreign -> FastifyReply -> Aff Unit
sendStatus code body reply = do
  _ <- liftEffect $ F.status (StatusCode code) reply
  F.sendJson body reply

-- | Attribute values for exactly the schema's attributes, all non-empty.
parseAttributes :: Schema -> Foreign -> Either String (Object String)
parseAttributes schema raw = case read raw of
  Left _ -> Left "expected an object of attribute values"
  Right (attributes :: Object String)
    | sort (Object.keys attributes) /= sort schema.attrNames ->
      Left $ "expected exactly the attributes " <> joinWith ", " schema.attrNames
    | otherwise -> case Object.keys $ Object.filter (_ == "") attributes of
      [] -> Right attributes
      missing -> Left $ "missing values for " <> joinWith ", " missing

offer :: Env -> Object String -> Aff Credentials.OfferInvitation
offer env attributes = Credentials.createOfferInvitation env.cfg.protocol
  { label: "PureScript Credo issuer", domain: env.cfg.publicUrl } env.credDefId attributes env.agent

submitForm :: Env -> FastifyRequest -> FastifyReply -> Aff Unit
submitForm env req reply = do
  body <- liftEffect (F.body req)
  case body # maybe (Left "empty form") (parseAttributes env.cfg.schema) of
    Left error -> sendPage 400
      (formPage env.cfg.schema env.credDefId { values: formValues body, error: Just error }) reply
    Right attributes -> do
      { credentialExchange } <- offer env attributes
      redirect ("/issuances/" <> un CredentialExchangeId credentialExchange.id) reply
  where
  formValues = maybe Object.empty $ either (const Object.empty) identity <<< read

showIssuance :: Env -> Maybe String -> FastifyReply -> Aff Unit
showIssuance env mid reply = mid
  # maybe (pure Nothing) (\id -> Credentials.findById (CredentialExchangeId id) env.agent)
  >>= case _ of
    Nothing -> sendPage 404 notFoundPage reply
    Just c -> do
      let
        url = c.outOfBandId <#> shortInvitationUrl env.cfg.publicUrl
      invitation <- url # traverse \u -> Qr.toDataUrl u <#> { qr: _, url: u }
      sendPage 200 (issuancePage invitation (Credentials.outcomeOf c)) reply

createIssuanceJson :: Env -> FastifyRequest -> FastifyReply -> Aff Unit
createIssuanceJson env req reply = do
  body <- liftEffect $ F.body req
  case
    body
      >>= (read >>> hush)
      # maybe (Left "expected { attributes }") \({ attributes } :: { attributes :: Foreign }) ->
          parseAttributes env.cfg.schema attributes
  of
    Left error -> sendStatus 400 (write { error }) reply
    Right attributes -> do
      { credentialExchange, invitationUrl } <- offer env attributes
      F.sendJson (write { id: credentialExchange.id, invitationUrl }) reply

getIssuanceJson :: Env -> Maybe String -> FastifyReply -> Aff Unit
getIssuanceJson env mid reply = mid
  # maybe (pure Nothing) (\id -> Credentials.getOutcome (CredentialExchangeId id) env.agent)
  >>= case _ of
    Nothing -> sendStatus 404 (write { error: "not found" }) reply
    Just o -> F.sendJson (outcomeJson o) reply

outcomeJson :: Outcome -> Foreign
outcomeJson = case _ of
  Pending s -> write { stage: "pending", state: credentialStateToString s }
  Issued -> write { stage: "issued" }
  Declined -> write { stage: "declined" }
  Abandoned reason -> write { stage: "abandoned", reason }
