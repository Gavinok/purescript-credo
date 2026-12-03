-- | Issuer side of DIDComm issue-credential with AnonCreds / Indy credential formats.
-- | Offer over an existing connection (`offerCredential`), or put the offer inside a connection invitation
-- | (`createOfferInvitation`) so a wallet connects and receives it in one scan.
module Credo.DidComm.Credentials
  ( CredentialProtocol(..)
  , CredentialExchange
  , CredentialStateChanged
  , Outcome(..)
  , outcomeOf
  , OfferInvitation
  , offerCredential
  , createOfferInvitation
  , findById
  , getOutcome
  , onStateChanged
  , waitForState
  , waitForOutcome
  )
  where

import Prelude

import Credo.Agent (Agent, AnonCreds, Credentials, DidComm, shortInvitationUrl)
import Credo.DidComm.CredentialState (CredentialState, isFinal)
import Credo.DidComm.CredentialState as CredentialState
import Credo.Internal (awaitEvent, decodeAff, decodeOrThrow)
import Credo.Types (ConnectionId, CredDefId, CredentialExchangeId, OutOfBandId, Url)
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..))
import Data.Show.Generic (genericShow)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn2, runEffectFn2)
import Foreign (Foreign)
import Foreign.Object (Object)
import Promise (Promise)
import Promise.Aff (toAffE)

-- | Protocol + format to offer with. `V1Indy` is what BC Wallet credentials have historically used;
-- | the `Indy` variants send the credential definition id in its legacy unqualified form.
data CredentialProtocol = V1Indy | V2Indy | V2AnonCreds

derive instance Eq CredentialProtocol
derive instance Generic CredentialProtocol _
instance Show CredentialProtocol where
  show = genericShow

encodeProtocol :: CredentialProtocol -> { protocolVersion :: String, format :: String }
encodeProtocol = case _ of
  V1Indy -> { protocolVersion: "v1", format: "indy" }
  V2Indy -> { protocolVersion: "v2", format: "indy" }
  V2AnonCreds -> { protocolVersion: "v2", format: "anoncreds" }

-- | Immutable snapshot of a `DidCommCredentialExchangeRecord`.
type CredentialExchange =
  { id :: CredentialExchangeId
  , state :: CredentialState
  , threadId :: String
  , protocolVersion :: String
  , connectionId :: Maybe ConnectionId
  , errorMessage :: Maybe String
  -- | For offers made with `createOfferInvitation`: the invitation, see `Credo.Agent.shortInvitationUrl`.
  , outOfBandId :: Maybe OutOfBandId
  }

type CredentialStateChanged =
  { credentialExchange :: CredentialExchange, previousState :: Maybe CredentialState }

-- | How an offer ended up, from the issuer's point of view.
data Outcome
  = Pending CredentialState
  -- | The holder stored the credential and acknowledged it.
  | Issued
  -- | The holder declined the offer.
  | Declined
  -- | The exchange was abandoned, e.g. after a problem report.
  | Abandoned (Maybe String)

derive instance Eq Outcome
derive instance Generic Outcome _
instance Show Outcome where
  show = genericShow

-- | Every state is listed, so a new `CredentialState` constructor must be classified here.
outcomeOf :: CredentialExchange -> Outcome
outcomeOf c = case c.state of
  CredentialState.Done -> Issued
  CredentialState.Declined -> Declined
  CredentialState.Abandoned -> Abandoned c.errorMessage
  CredentialState.ProposalSent -> Pending c.state
  CredentialState.ProposalReceived -> Pending c.state
  CredentialState.OfferSent -> Pending c.state
  CredentialState.OfferReceived -> Pending c.state
  CredentialState.RequestSent -> Pending c.state
  CredentialState.RequestReceived -> Pending c.state
  CredentialState.CredentialIssued -> Pending c.state
  CredentialState.CredentialReceived -> Pending c.state
  CredentialState.UnknownCredentialState _ -> Pending c.state

type OfferInvitation = { credentialExchange :: CredentialExchange, invitationUrl :: Url }

type Issuer r = Agent (didcomm :: DidComm, anoncreds :: AnonCreds, credentials :: Credentials | r)

type Offer r =
  { protocol :: { protocolVersion :: String, format :: String }
  , credentialDefinitionId :: CredDefId
  , attributes :: Object String
  | r
  }

foreign import offerCredentialImpl ::
  forall m. EffectFn2 (Agent m) (Offer (connectionId :: ConnectionId)) (Promise Foreign)
foreign import createOfferInvitationImpl ::
  forall m. EffectFn2 (Agent m) (Offer (label :: String)) (Promise Foreign)
foreign import findByIdImpl :: forall m. EffectFn2 (Agent m) CredentialExchangeId (Promise Foreign)
foreign import onStateChangedImpl ::
  forall m. EffectFn2 (Agent m) (Foreign -> Effect Unit) (Effect Unit)

-- | Offer a credential with the given attribute values over an existing connection.
-- | `credentialDefinitionId` may be qualified (`did:indy:...`) or legacy; it is converted as the format requires.
offerCredential ::
  forall r.
  CredentialProtocol ->
  ConnectionId ->
  CredDefId ->
  Object String ->
  Issuer r ->
  Aff CredentialExchange
offerCredential p connectionId credentialDefinitionId attributes a = toAffE
    ( runEffectFn2 offerCredentialImpl a
        { connectionId, protocol: encodeProtocol p, credentialDefinitionId, attributes }
    )
  >>= decodeAff "CredentialExchange"

-- | An out-of-band invitation that creates a connection and carries the offer, e.g. rendered as a QR code.
-- | The returned exchange is in `OfferSent` straight away; `domain` is the URL base of the invitation.
createOfferInvitation ::
  forall r.
  CredentialProtocol ->
  { label :: String, domain :: String } ->
  CredDefId ->
  Object String ->
  Issuer r ->
  Aff OfferInvitation
createOfferInvitation p { label, domain } credentialDefinitionId attributes a = do
  r :: { credentialExchange :: CredentialExchange, outOfBandId :: OutOfBandId } <- toAffE
      ( runEffectFn2 createOfferInvitationImpl a
          { label, protocol: encodeProtocol p, credentialDefinitionId, attributes }
      )
    >>= decodeAff "OfferInvitation"
  -- The attached offer (with its key correctness proof) is too large for a QR code: hand out a short URL.
  pure
    { credentialExchange: r.credentialExchange
    , invitationUrl: shortInvitationUrl domain r.outOfBandId
    }

-- | `Nothing` if no exchange has this id.
findById :: forall r. CredentialExchangeId -> Issuer r -> Aff (Maybe CredentialExchange)
findById id a = toAffE (runEffectFn2 findByIdImpl a id) >>= decodeAff "Maybe CredentialExchange"

-- | Current outcome of an exchange, `Nothing` if no exchange has this id.
getOutcome :: forall r. CredentialExchangeId -> Issuer r -> Aff (Maybe Outcome)
getOutcome id a = map outcomeOf <$> findById id a

-- | Returns an unsubscribe action.
onStateChanged ::
  forall r. (CredentialStateChanged -> Effect Unit) -> Issuer r -> Effect (Effect Unit)
onStateChanged cb a =
  runEffectFn2 onStateChangedImpl a (cb <=< decodeOrThrow "CredentialStateChanged")

-- | Resolve once the exchange is in a state satisfying the predicate (checks current state too).
waitForState ::
  forall r.
  (CredentialState -> Boolean) -> CredentialExchangeId -> Issuer r -> Aff CredentialExchange
waitForState ok id a = awaitEvent current \done ->
  onStateChanged (\{ credentialExchange: c } -> when (c.id == id && ok c.state) (done c)) a
  where
  current = findById id a <#> (_ >>= \c -> if ok c.state then Just c else Nothing)

-- | Wait for the exchange to leave `Pending` and return how it ended.
waitForOutcome :: forall r. CredentialExchangeId -> Issuer r -> Aff Outcome
waitForOutcome id a = outcomeOf <$> waitForState isFinal id a
