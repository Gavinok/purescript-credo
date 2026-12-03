-- | Verifier side of DIDComm present-proof with AnonCreds / Indy proof formats.
module Credo.DidComm.Proofs
  ( ProofProtocol(..)
  , ProofExchange
  , ProofStateChanged
  , Presentation
  , Identifier
  , ConnectionlessRequest
  , requestProof
  , createConnectionlessRequest
  , getById
  , deleteById
  , getPresentation
  , onStateChanged
  , waitForState
  , waitForFinal
  ) where

import Prelude

import Credo.AnonCreds.ProofRequest (ProofRequest, encodeProofRequest)
import Credo.Agent (Agent, AnonCreds, DidComm)
import Credo.DidComm.State (ProofState, isFinal)
import Credo.Internal (awaitEvent, decodeAff, decodeOrThrow)
import Credo.Types (ConnectionId, CredDefId, ProofExchangeId, SchemaId, Url)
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
  }

type ProofStateChanged = { proofExchange :: ProofExchange, previousState :: Maybe ProofState }

type Identifier = { schemaId :: SchemaId, credDefId :: CredDefId, revRegId :: Maybe String, timestamp :: Maybe Int }

-- | Revealed values keyed by the referents used in the `ProofRequest`.
-- | `predicates` lists referents of predicates the holder proved.
type Presentation =
  { revealedAttrs :: Object String
  , revealedAttrGroups :: Object (Object String)
  , predicates :: Array String
  , identifiers :: Array Identifier
  }

type ConnectionlessRequest = { proofExchange :: ProofExchange, invitationUrl :: Url }

type Verifier r = Agent (didcomm :: DidComm, anoncreds :: AnonCreds | r)

type Req r = { protocol :: { protocolVersion :: String, format :: String }, request :: Foreign | r }

foreign import requestProofImpl :: forall m. EffectFn2 (Agent m) (Req (connectionId :: ConnectionId)) (Promise Foreign)
foreign import createConnectionlessRequestImpl ::
  forall m. EffectFn2 (Agent m) (Req (domain :: String)) (Promise Foreign)

foreign import getByIdImpl :: forall m. EffectFn2 (Agent m) ProofExchangeId (Promise Foreign)
foreign import deleteByIdImpl :: forall m. EffectFn2 (Agent m) ProofExchangeId (Promise Unit)
foreign import getPresentationImpl :: forall m. EffectFn2 (Agent m) ProofExchangeId (Promise Foreign)
foreign import onStateChangedImpl :: forall m. EffectFn2 (Agent m) (Foreign -> Effect Unit) (Effect Unit)

-- | Send a proof request over an existing connection.
requestProof :: forall r. ProofProtocol -> ConnectionId -> ProofRequest -> Verifier r -> Aff ProofExchange
requestProof p connectionId req a =
  toAffE (runEffectFn2 requestProofImpl a { connectionId, protocol: encodeProtocol p, request: encodeProofRequest req })
    >>= decodeAff "ProofExchange"

-- | Connectionless (out-of-band) proof request, e.g. rendered as a QR code for a mobile wallet.
-- | `domain` is the URL base of the returned invitation.
createConnectionlessRequest ::
  forall r. ProofProtocol -> String -> ProofRequest -> Verifier r -> Aff ConnectionlessRequest
createConnectionlessRequest p domain req a =
  toAffE
    ( runEffectFn2 createConnectionlessRequestImpl a
        { domain, protocol: encodeProtocol p, request: encodeProofRequest req }
    )
    >>= decodeAff "ConnectionlessRequest"

getById :: forall r. ProofExchangeId -> Verifier r -> Aff ProofExchange
getById id a = toAffE (runEffectFn2 getByIdImpl a id) >>= decodeAff "ProofExchange"

deleteById :: forall r. ProofExchangeId -> Verifier r -> Aff Unit
deleteById id a = toAffE (runEffectFn2 deleteByIdImpl a id)

-- | Revealed data, once a presentation has been received. Check `isVerified` on the exchange too.
getPresentation :: forall r. ProofExchangeId -> Verifier r -> Aff (Maybe Presentation)
getPresentation id a = toAffE (runEffectFn2 getPresentationImpl a id) >>= decodeAff "Presentation"

-- | Returns an unsubscribe action.
onStateChanged :: forall r. (ProofStateChanged -> Effect Unit) -> Verifier r -> Effect (Effect Unit)
onStateChanged cb a = runEffectFn2 onStateChangedImpl a (cb <=< decodeOrThrow "ProofStateChanged")

-- | Resolve once the exchange is in a state satisfying the predicate (checks current state too).
waitForState :: forall r. (ProofState -> Boolean) -> ProofExchangeId -> Verifier r -> Aff ProofExchange
waitForState ok id a = awaitEvent current \done ->
  onStateChanged (\{ proofExchange: p } -> when (p.id == id && ok p.state) (done p)) a
  where
  current = getById id a <#> \p -> if ok p.state then Just p else Nothing

-- | Wait for `Done`, `Declined` or `Abandoned`.
waitForFinal :: forall r. ProofExchangeId -> Verifier r -> Aff ProofExchange
waitForFinal = waitForState isFinal
