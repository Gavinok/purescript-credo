-- | Verifier side of DIDComm present-proof with AnonCreds / Indy proof formats.
module Credo.DidComm.Proofs
  ( ProofProtocol(..)
  , ProofExchange
  , ProofStateChanged
  , Presentation
  , Outcome(..)
  , outcomeOf
  , outcomeFor
  , Identifier
  , ConnectionlessRequest
  , requestProof
  , createConnectionlessRequest
  , findById
  , deleteById
  , getOutcome
  , onStateChanged
  , waitForState
  , waitForOutcome
  )
  where

import Prelude

import Credo.Agent (Agent, AnonCreds, DidComm, Proofs)
import Credo.AnonCreds.ProofRequest (ValidProofRequest, encodeProofRequest)
import Credo.DidComm.ProofState (ProofState, isFinal)
import Credo.DidComm.ProofState as ProofState
import Credo.Internal (awaitEvent, decodeAff, decodeOrThrow)
import Credo.Types (ConnectionId, CredDefId, ProofExchangeId, SchemaId, Url)
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..), maybe)
import Data.Show.Generic (genericShow)
import Data.Traversable (traverse)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn2, runEffectFn2)
import Foreign (Foreign)
import Foreign.Object (Object)
import Promise (Promise)
import Promise.Aff (toAffE)

-- | Protocol + format to request with. BC Wallet and ACA-Py understand all three;
-- | `V1Indy` is the most widely supported.
data ProofProtocol = V1Indy | V2Indy | V2AnonCreds

derive instance Generic ProofProtocol _
instance Show ProofProtocol where
  show = genericShow

derive instance Eq ProofProtocol

encodeProtocol :: ProofProtocol -> { protocolVersion :: String, format :: String }
encodeProtocol = case _ of
  V1Indy -> { protocolVersion: "v1", format: "indy" }
  V2Indy -> { protocolVersion: "v2", format: "indy" }
  V2AnonCreds -> { protocolVersion: "v2", format: "anoncreds" }

-- | Immutable snapshot of a `DidCommProofExchangeRecord`.
type ProofExchange =
  { id :: ProofExchangeId
  , state :: ProofState
  , threadId :: String
  , protocolVersion :: String
  , connectionId :: Maybe ConnectionId
  , isVerified :: Maybe Boolean
  , errorMessage :: Maybe String
  -- | For connectionless requests: the invitation URL to show the holder (e.g. as a QR code).
  , invitationUrl :: Maybe Url
  }

type ProofStateChanged = { proofExchange :: ProofExchange, previousState :: Maybe ProofState }

type Identifier =
  { schemaId :: SchemaId, credDefId :: CredDefId, revRegId :: Maybe String, timestamp :: Maybe Int }

-- | Revealed values keyed by the referents used in the `ProofRequest`.
-- | `predicates` lists referents of predicates the holder proved.
type Presentation =
  { revealedAttrs :: Object String
  , revealedAttrGroups :: Object (Object String)
  , predicates :: Array String
  , identifiers :: Array Identifier
  }

type ConnectionlessRequest = { proofExchange :: ProofExchange, invitationUrl :: Url }

type Verifier r = Agent (didcomm :: DidComm, anoncreds :: AnonCreds, proofs :: Proofs | r)

type Req r = { protocol :: { protocolVersion :: String, format :: String }, request :: Foreign | r }

foreign import requestProofImpl ::
  forall m. EffectFn2 (Agent m) (Req (connectionId :: ConnectionId)) (Promise Foreign)
foreign import createConnectionlessRequestImpl ::
  forall m. EffectFn2 (Agent m) (Req (domain :: String)) (Promise Foreign)

foreign import findByIdImpl :: forall m. EffectFn2 (Agent m) ProofExchangeId (Promise Foreign)
foreign import deleteByIdImpl :: forall m. EffectFn2 (Agent m) ProofExchangeId (Promise Unit)
foreign import getPresentationImpl ::
  forall m. EffectFn2 (Agent m) ProofExchangeId (Promise Foreign)
foreign import onStateChangedImpl ::
  forall m. EffectFn2 (Agent m) (Foreign -> Effect Unit) (Effect Unit)

-- | Send a proof request over an existing connection.
requestProof ::
  forall r. ProofProtocol -> ConnectionId -> ValidProofRequest -> Verifier r -> Aff ProofExchange
requestProof p connectionId req a = toAffE
    ( runEffectFn2 requestProofImpl a
        { connectionId, protocol: encodeProtocol p, request: encodeProofRequest req }
    )
  >>= decodeAff "ProofExchange"

-- | Connectionless (out-of-band) proof request, e.g. rendered as a QR code for a mobile wallet.
-- | `domain` is the URL base of the returned invitation.
createConnectionlessRequest ::
  forall r. ProofProtocol -> String -> ValidProofRequest -> Verifier r -> Aff ConnectionlessRequest
createConnectionlessRequest p domain req a = toAffE
    ( runEffectFn2 createConnectionlessRequestImpl a
        { domain, protocol: encodeProtocol p, request: encodeProofRequest req }
    )
  >>= decodeAff "ConnectionlessRequest"

-- | `Nothing` if no exchange has this id.
findById :: forall r. ProofExchangeId -> Verifier r -> Aff (Maybe ProofExchange)
findById id a = toAffE (runEffectFn2 findByIdImpl a id) >>= decodeAff "Maybe ProofExchange"

deleteById :: forall r. ProofExchangeId -> Verifier r -> Aff Unit
deleteById id a = toAffE (runEffectFn2 deleteByIdImpl a id)

fetchPresentation :: forall r. ProofExchangeId -> Verifier r -> Aff (Maybe Presentation)
fetchPresentation id a = toAffE (runEffectFn2 getPresentationImpl a id) >>= decodeAff "Presentation"

-- | How a proof request ended up, from the verifier's point of view.
-- | Only `Verified` carries revealed data, so unverified data cannot be used by accident.
data Outcome
  = Pending ProofState
  | Verified Presentation
  -- | The presentation was received but did not verify (or could not be read).
  | Rejected (Maybe String)
  -- | The holder declined to present.
  | Declined
  -- | The exchange was abandoned, e.g. after a problem report.
  | Abandoned (Maybe String)

-- | Pure interpretation of an exchange snapshot, plus its presentation if one is available.
-- | Every state is listed, so a new `ProofState` constructor must be classified here.
outcomeOf :: ProofExchange -> Maybe Presentation -> Outcome
outcomeOf p presentation = case p.state of
  ProofState.Done -> case p.isVerified of
    Just true -> maybe (Rejected (Just "verified but no presentation found")) Verified presentation
    Just false -> Rejected p.errorMessage
    Nothing -> Rejected (Just "done without a verification result")
  ProofState.Declined -> Declined
  ProofState.Abandoned -> Abandoned p.errorMessage
  ProofState.ProposalSent -> inProgress
  ProofState.ProposalReceived -> inProgress
  ProofState.RequestSent -> inProgress
  ProofState.RequestReceived -> inProgress
  ProofState.PresentationSent -> inProgress
  ProofState.PresentationReceived -> inProgress
  ProofState.UnknownProofState _ -> inProgress
  where
  -- Verification can fail before the exchange reaches `Done`.
  inProgress = if p.isVerified == Just false then Rejected p.errorMessage else Pending p.state

-- | Outcome of an exchange snapshot you already have; fetches the presentation only if it verified.
outcomeFor :: forall r. ProofExchange -> Verifier r -> Aff Outcome
outcomeFor p a =
  outcomeOf p <$> if p.isVerified == Just true then fetchPresentation p.id a else pure Nothing

-- | Current outcome of an exchange, `Nothing` if no exchange has this id.
getOutcome :: forall r. ProofExchangeId -> Verifier r -> Aff (Maybe Outcome)
getOutcome id a = findById id a >>= traverse (flip outcomeFor a)

-- | Returns an unsubscribe action.
onStateChanged :: forall r. (ProofStateChanged -> Effect Unit) -> Verifier r -> Effect (Effect Unit)
onStateChanged cb a = runEffectFn2 onStateChangedImpl a (cb <=< decodeOrThrow "ProofStateChanged")

-- | Resolve once the exchange is in a state satisfying the predicate (checks current state too).
-- | Waits for the exchange to appear if it does not exist yet.
waitForState ::
  forall r. (ProofState -> Boolean) -> ProofExchangeId -> Verifier r -> Aff ProofExchange
waitForState ok id a = awaitEvent current \done ->
  onStateChanged (\{ proofExchange: p } -> when (p.id == id && ok p.state) (done p)) a
  where
  current = findById id a <#> (_ >>= \p -> if ok p.state then Just p else Nothing)

-- | Wait for the exchange to leave `Pending` and return how it ended.
waitForOutcome :: forall r. ProofExchangeId -> Verifier r -> Aff Outcome
waitForOutcome id a = waitForState isFinal id a >>= flip outcomeFor a
