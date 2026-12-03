module Test.Main where

import Prelude

import Credo.Agent (VerifierAgent, initialize, makeAgent, shutdown)
import Credo.AnonCreds.ProofRequest (ProofRequest, attr, attrGroup, credDefId, encodeProofRequest, gte, predicate, schemaName)
import Credo.DidComm.Connections as Connections
import Credo.DidComm.Proofs (ProofProtocol(..))
import Credo.DidComm.Proofs as Proofs
import Credo.DidComm.State (DidExchangeState(..), ProofState(..), didExchangeStateFromString, proofStateFromString)
import Credo.Types (CredDefId)
import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Traversable (for_)
import Effect (Effect)
import Effect.Aff (Aff, bracket)
import Effect.Class (liftEffect)
import Foreign.Object as Object
import Credo.Testkit (Setup, didExchangeStateValues, makeRegistry, proofStateValues, receiveInvitationUrl, respondToRequests, setupHolder, shutdownPeer)
import Test.Spec (SpecT, afterAll, beforeAll, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldNotEqual)
import Test.Spec.Reporter (consoleReporter)
import Test.Spec.Runner.Node (runSpecAndExitProcess')
import Test.Spec.Runner.Node.Config as Cfg
import Yoga.JSON (writeJSON)

main :: Effect Unit
main = runSpecAndExitProcess' @Effect
  { defaultConfig: Cfg.defaultConfig { timeout = Just (Milliseconds 60000.0) }, parseCLIOptions: true }
  [ consoleReporter ]
  do
    unitSpec
    integrationSpec

unitSpec :: SpecT Aff Unit Effect Unit
unitSpec = describe "unit" do
  it "decodes every Credo proof state" do
    for_ proofStateValues \s -> case proofStateFromString s of
      UnknownProofState u -> u `shouldEqual` "<known state>"
      _ -> pure unit
  it "decodes every Credo DID exchange state" do
    for_ didExchangeStateValues \s -> case didExchangeStateFromString s of
      UnknownDidExchangeState u -> u `shouldEqual` "<known state>"
      _ -> pure unit
  it "encodes proof requests in Credo's snake_case shape" do
    let
      req =
        { name: "n"
        , version: "1.0"
        , requestedAttributes: Object.singleton "a" (attrGroup [ "x", "y" ] [ schemaName "s" ])
        , requestedPredicates: Object.singleton "p" (predicate "age" gte 19 [])
        , nonRevoked: Nothing
        }
    writeJSON (encodeProofRequest req) `shouldEqual`
      """{"version":"1.0","requested_predicates":{"p":{"restrictions":[],"p_value":19,"p_type":">=","name":"age"}},"requested_attributes":{"a":{"restrictions":[{"schema_name":"s"}],"names":["x","y"]}},"name":"n"}"""

type Env = { verifier :: VerifierAgent, setup :: Setup }

personRequest :: CredDefId -> ProofRequest
personRequest cd =
  { name: "person"
  , version: "1.0"
  , requestedAttributes: Object.singleton "name" (attr "given_names" [ credDefId cd ])
  , requestedPredicates: Object.singleton "adult" (predicate "age" gte 19 [ credDefId cd ])
  , nonRevoked: Nothing
  }

setupEnv :: Aff Env
setupEnv = do
  registry <- liftEffect makeRegistry
  setup <- setupHolder
    { registry
    , issuerPort: 9102
    , holderPort: 9103
    , attributes: Object.fromHomogeneous { given_names: "Alice", age: "30" }
    }
  verifier <- liftEffect $ makeAgent
    { storeId: "verifier"
    , storeKey: "verifier"
    , endpoints: [ "http://localhost:9101" ]
    , inboundPort: 9101
    , inMemory: true
    , registries: [ registry ]
    }
  initialize verifier
  pure { verifier, setup }

teardownEnv :: Env -> Aff Unit
teardownEnv { verifier, setup } = shutdown verifier *> shutdownPeer setup.issuer *> shutdownPeer setup.holder

-- | Run `f` while the fixture holder presents (`true`) or declines (`false`).
withHolder :: forall a. Boolean -> Env -> Aff a -> Aff a
withHolder present env f = bracket (liftEffect $ respondToRequests present env.setup.holder) liftEffect (const f)

integrationSpec :: SpecT Aff Unit Effect Unit
integrationSpec = beforeAll setupEnv $ afterAll teardownEnv $ describe "PureScript verifier <-> Credo holder" do
  for_ [ V1Indy, V2Indy, V2AnonCreds ] \proto ->
    it ("verifies a connectionless request (" <> show proto <> ")") \env -> withHolder true env do
      { proofExchange, invitationUrl } <- Proofs.createConnectionlessRequest proto "http://localhost:9101"
        (personRequest env.setup.credDefId)
        env.verifier
      proofExchange.state `shouldEqual` RequestSent
      receiveInvitationUrl invitationUrl env.setup.holder
      p <- Proofs.waitForFinal proofExchange.id env.verifier
      p.state `shouldEqual` Done
      p.isVerified `shouldEqual` Just true
      pres <- Proofs.getPresentation p.id env.verifier
      (pres <#> _.revealedAttrs) `shouldEqual` Just (Object.singleton "name" "Alice")
      (pres <#> _.predicates) `shouldEqual` Just [ "adult" ]
      (pres <#> map _.credDefId <<< _.identifiers) `shouldEqual` Just [ env.setup.credDefId ]

  it "verifies over a connection" \env -> withHolder true env do
    inv <- Connections.createInvitation { label: "verifier", domain: "http://localhost:9101" } env.verifier
    receiveInvitationUrl inv.invitationUrl env.setup.holder
    conn <- Connections.waitForConnection inv.outOfBandId env.verifier
    conn.state `shouldEqual` Completed
    req <- Proofs.requestProof V2AnonCreds conn.id (personRequest env.setup.credDefId) env.verifier
    p <- Proofs.waitForFinal req.id env.verifier
    p.isVerified `shouldEqual` Just true

  it "reports a declined request" \env -> withHolder false env do
    { proofExchange, invitationUrl } <- Proofs.createConnectionlessRequest V1Indy "http://localhost:9101"
      (personRequest env.setup.credDefId)
      env.verifier
    receiveInvitationUrl invitationUrl env.setup.holder
    p <- Proofs.waitForFinal proofExchange.id env.verifier
    p.state `shouldNotEqual` Done
    p.isVerified `shouldEqual` Nothing
