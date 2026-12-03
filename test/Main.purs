module Test.Main where

import Prelude

import Control.Monad.Error.Class (throwError)
import Credo.Agent (VerifierAgent, initialize, makeVerifierAgent, shutdown)
import Credo.AnonCreds.ProofRequest
  ( PredicateType(..)
  , ValidProofRequest
  , attr
  , attrGroup
  , credDefId
  , encodeProofRequest
  , issuerDid
  , predicate
  , schemaName
  , validateProofRequest
  )
import Credo.DidComm.Connections as Connections
import Credo.DidComm.CredentialState
  (credentialStateFromString, credentialStateToString, knownCredentialStates)
import Credo.DidComm.CredentialState as CredentialState
import Credo.DidComm.DidExchangeState (didExchangeStateFromString, knownDidExchangeStates)
import Credo.DidComm.DidExchangeState as DidExchangeState
import Credo.DidComm.ProofState
  (ProofState(..), isFinal, knownProofStates, proofStateFromString, proofStateToString)
import Credo.DidComm.Proofs (ProofProtocol(..), outcomeOf)
import Credo.DidComm.Proofs as Proofs
import Credo.Testkit
  ( credentialStateValues
  , Setup
  , didExchangeStateValues
  , makeRegistry
  , proofStateValues
  , receiveInvitationUrl
  , respondToRequests
  , setupHolder
  , shutdownPeer
  )
import Credo.Types (CredDefId(..), Did(..), ProofExchangeId(..))
import Data.Array (length)
import Data.Array as Array
import Data.Either (Either(..), either, hush)
import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Traversable (for_)
import Effect (Effect)
import Effect.Aff (Aff, bracket)
import Effect.Class (liftEffect)
import Effect.Exception (error)
import Foreign.Object as Object
import Partial.Unsafe (unsafeCrashWith)
import Test.Spec (SpecT, afterAll, beforeAll, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)
import Test.Spec.Reporter (consoleReporter)
import Test.Spec.Runner.Node (runSpecAndExitProcess')
import Test.Spec.Runner.Node.Config as Cfg
import Yoga.JSON (class ReadForeign, readJSON, writeJSON)

main :: Effect Unit
main = runSpecAndExitProcess' @Effect
  { defaultConfig: Cfg.defaultConfig { timeout = Just (Milliseconds 60000.0) }
  , parseCLIOptions: true
  }
  [ consoleReporter ] do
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
      DidExchangeState.UnknownDidExchangeState u -> u `shouldEqual` "<known state>"
      _ -> pure unit
  it "round-trips every known proof state through its string form" do
    for_ knownProofStates \st -> proofStateFromString (proofStateToString st) `shouldEqual` st
  it "never ends a wait on an unknown proof state" do
    isFinal (proofStateFromString "from-the-future") `shouldEqual` false
    isFinal Done `shouldEqual` true
    isFinal Declined `shouldEqual` true
    isFinal RequestSent `shouldEqual` false
  it "decodes every Credo credential state" do
    for_ credentialStateValues \s -> case credentialStateFromString s of
      CredentialState.UnknownCredentialState u -> u `shouldEqual` "<known state>"
      _ -> pure unit
    length knownCredentialStates `shouldEqual` length credentialStateValues
    for_ knownCredentialStates \st ->
      credentialStateFromString (credentialStateToString st) `shouldEqual` st
  it "knows every DID exchange state" do
    length knownDidExchangeStates `shouldEqual` length didExchangeStateValues
  it "reads and writes predicate operators" do
    for_ [ AtLeast, MoreThan, AtMost, LessThan ] \t -> readJSON_ (writeJSON t) `shouldEqual` Just t
    (readJSON_ "\"=\"" :: Maybe PredicateType) `shouldEqual` Nothing
  describe "outcomeOf" do
    it "is Pending until the exchange is done" do
      isPending (outcomeOf (exchange RequestSent Nothing) Nothing) `shouldEqual` true
      isPending (outcomeOf (exchange PresentationReceived Nothing) Nothing) `shouldEqual` true
    it "is Rejected when verification failed, whatever the state" do
      isRejected (outcomeOf (exchange Done (Just false)) Nothing) `shouldEqual` true
      isRejected (outcomeOf (exchange PresentationReceived (Just false)) Nothing) `shouldEqual` true
    it "never reports Done without a result as verified" do
      isRejected (outcomeOf (exchange Done Nothing) Nothing) `shouldEqual` true
      isRejected (outcomeOf (exchange Done (Just true)) Nothing) `shouldEqual` true
    it "is Verified only with a presentation" do
      isVerified (outcomeOf (exchange Done (Just true)) (Just emptyPresentation)) `shouldEqual` true
  it "rejects restrictions that require two different values for one key, reporting every conflict"
    do
      let
        req =
          { name: "n"
          , version: "1.0"
          , requestedAttributes: Object.fromHomogeneous
              { a: attr "x" [ schemaName "A" <> schemaName "B", schemaName "C" ]
              , b: attr "y" [ schemaName "D" <> schemaName "D" ]
              }
          , requestedPredicates: Object.singleton "p"
              (predicate "age" AtLeast 19 [ issuerDid (Did "1") <> issuerDid (Did "2") ])
          , nonRevoked: Nothing
          }
      either (Array.fromFoldable >>> map (\c -> c.referent <> "." <> c.key)) (const [])
          (validateProofRequest req)
        `shouldEqual` [ "a.schema_name", "p.issuer_did" ]
  it "combines restrictions associatively" do
    let
      enc r = either (const "invalid") (writeJSON <<< encodeProofRequest) $ validateProofRequest
        { name: "n"
        , version: "1"
        , requestedAttributes: Object.singleton "a" (attr "x" [ r ])
        , requestedPredicates: Object.empty
        , nonRevoked: Nothing
        }
      a = schemaName "s"
      b = issuerDid (Did "d")
      c = credDefId (CredDefId "c")
    enc ((a <> b) <> c) `shouldEqual` enc (a <> (b <> c))
  it "encodes proof requests in Credo's snake_case shape" do
    let
      req =
        { name: "n"
        , version: "1.0"
        , requestedAttributes: Object.singleton "a" (attrGroup [ "x", "y" ] [ schemaName "s" ])
        , requestedPredicates: Object.singleton "p" (predicate "age" AtLeast 19 [])
        , nonRevoked: Nothing
        }
    map (writeJSON <<< encodeProofRequest) (validateProofRequest req)
      `shouldEqual` Right
                      """{"version":"1.0","requested_predicates":{"p":{"restrictions":[],"p_value":19,"p_type":">=","name":"age"}},"requested_attributes":{"a":{"restrictions":[{"schema_name":"s"}],"names":["x","y"]}},"name":"n"}"""

expectVerified :: Proofs.Outcome -> Aff Proofs.Presentation
expectVerified = case _ of
  Proofs.Verified p -> pure p
  Proofs.Pending s -> throwError (error ("still pending: " <> show s))
  Proofs.Rejected r -> throwError (error ("rejected: " <> show r))
  Proofs.Declined -> throwError (error "declined")
  Proofs.Abandoned r -> throwError (error (("abandoned: " <> show r)))

exchange :: ProofState -> Maybe Boolean -> Proofs.ProofExchange
exchange state verification =
  { id: ProofExchangeId "x"
  , state
  , threadId: "t"
  , protocolVersion: "v1"
  , connectionId: Nothing
  , isVerified: verification
  , errorMessage: Nothing
  , invitationUrl: Nothing
  }

emptyPresentation :: Proofs.Presentation
emptyPresentation =
  { revealedAttrs: Object.empty, revealedAttrGroups: Object.empty, predicates: [], identifiers: [] }

isPending :: Proofs.Outcome -> Boolean
isPending = case _ of
  Proofs.Pending _ -> true
  _ -> false

isRejected :: Proofs.Outcome -> Boolean
isRejected = case _ of
  Proofs.Rejected _ -> true
  _ -> false

isVerified :: Proofs.Outcome -> Boolean
isVerified = case _ of
  Proofs.Verified _ -> true
  _ -> false

readJSON_ :: forall a. ReadForeign a => String -> Maybe a
readJSON_ = hush <<< readJSON

type Env = { verifier :: VerifierAgent, setup :: Setup }

-- | Test-only: these literal requests have no conflicting restrictions.
personRequest :: CredDefId -> ValidProofRequest
personRequest cd =
  either (\_ -> unsafeCrashWith "personRequest is invalid") identity $ validateProofRequest
    { name: "person"
    , version: "1.0"
    , requestedAttributes: Object.singleton "name" (attr "given_names" [ credDefId cd ])
    , requestedPredicates: Object.singleton "adult" (predicate "age" AtLeast 19 [ credDefId cd ])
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
  verifier <- liftEffect $ makeVerifierAgent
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
teardownEnv { verifier, setup } =
  shutdown verifier *> shutdownPeer setup.issuer *> shutdownPeer setup.holder

-- | Run `f` while the fixture holder presents (`true`) or declines (`false`).
withHolder :: forall a. Boolean -> Env -> Aff a -> Aff a
withHolder present env f =
  bracket (liftEffect $ respondToRequests present env.setup.holder) liftEffect (const f)

integrationSpec :: SpecT Aff Unit Effect Unit
integrationSpec =
  beforeAll setupEnv $ afterAll teardownEnv $ describe "PureScript verifier <-> Credo holder" do
    for_ [ V1Indy, V2Indy, V2AnonCreds ] \proto ->
      it ("verifies a connectionless request (" <> show proto <> ")") \env -> withHolder true env do
        { proofExchange, invitationUrl } <-
          Proofs.createConnectionlessRequest proto "http://localhost:9101"
            (personRequest env.setup.credDefId) env.verifier
        proofExchange.state `shouldEqual` RequestSent
        receiveInvitationUrl invitationUrl env.setup.holder
        pres <- Proofs.waitForOutcome proofExchange.id env.verifier >>= expectVerified
        pres.revealedAttrs `shouldEqual` Object.singleton "name" "Alice"
        pres.predicates `shouldEqual` [ "adult" ]
        map _.credDefId pres.identifiers `shouldEqual` [ env.setup.credDefId ]

    it "verifies over a connection" \env -> withHolder true env do
      inv <- Connections.createInvitation { label: "verifier", domain: "http://localhost:9101" }
        env.verifier
      receiveInvitationUrl inv.invitationUrl env.setup.holder
      conn <- Connections.waitForConnection inv.outOfBandId env.verifier
      conn.state `shouldEqual` DidExchangeState.Completed
      req <-
        Proofs.requestProof V2AnonCreds conn.id (personRequest env.setup.credDefId) env.verifier
      void $ Proofs.waitForOutcome req.id env.verifier >>= expectVerified

    it "reports a declined request" \env -> withHolder false env do
      { proofExchange, invitationUrl } <-
        Proofs.createConnectionlessRequest V1Indy "http://localhost:9101"
          (personRequest env.setup.credDefId) env.verifier
      receiveInvitationUrl invitationUrl env.setup.holder
      o <- Proofs.waitForOutcome proofExchange.id env.verifier
      case o of
        Proofs.Declined -> pure unit
        Proofs.Abandoned _ -> pure unit
        _ -> fail "expected declined or abandoned"
