-- | DIDComm connections (verifier side: invite, then wait for the holder to connect).
module Credo.DidComm.Connections
  ( Connection
  , ConnectionStateChanged
  , Invitation
  , createInvitation
  , getById
  , onStateChanged
  , waitForConnection
  ) where

import Prelude

import Credo.Agent (Agent, DidComm)
import Credo.DidComm.State (DidExchangeState(..))
import Credo.Internal (awaitEvent, decodeAff, decodeOrThrow)
import Credo.Types (ConnectionId, OutOfBandId, Url)
import Data.Array (find)
import Data.Maybe (Maybe)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn2, mkEffectFn1, runEffectFn2)
import Foreign (Foreign)
import Promise (Promise)
import Promise.Aff (toAffE)

type Connection =
  { id :: ConnectionId
  , state :: DidExchangeState
  , outOfBandId :: Maybe OutOfBandId
  , theirLabel :: Maybe String
  , did :: Maybe String
  , theirDid :: Maybe String
  }

type ConnectionStateChanged = { connection :: Connection, previousState :: Maybe DidExchangeState }

type Invitation = { outOfBandId :: OutOfBandId, invitationUrl :: Url }

foreign import createInvitationImpl ::
  forall m. EffectFn2 (Agent m) { label :: String, domain :: String } (Promise Foreign)

foreign import getByIdImpl :: forall m. EffectFn2 (Agent m) ConnectionId (Promise Foreign)
foreign import findAllByOutOfBandIdImpl :: forall m. EffectFn2 (Agent m) OutOfBandId (Promise Foreign)
foreign import onStateChangedImpl :: forall m. EffectFn2 (Agent m) (Foreign -> Effect Unit) (Effect Unit)

-- | Out-of-band invitation with handshake. `domain` is the URL base for the invitation link.
createInvitation :: forall r. { label :: String, domain :: String } -> Agent (didcomm :: DidComm | r) -> Aff Invitation
createInvitation o a = toAffE (runEffectFn2 createInvitationImpl a o) >>= decodeAff "Invitation"

getById :: forall r. ConnectionId -> Agent (didcomm :: DidComm | r) -> Aff Connection
getById id a = toAffE (runEffectFn2 getByIdImpl a id) >>= decodeAff "Connection"

-- | Returns an unsubscribe action.
onStateChanged ::
  forall r. (ConnectionStateChanged -> Effect Unit) -> Agent (didcomm :: DidComm | r) -> Effect (Effect Unit)
onStateChanged cb a = runEffectFn2 onStateChangedImpl a (cb <=< decodeOrThrow "ConnectionStateChanged")

-- | Resolve once the connection created from `outOfBandId` completes.
waitForConnection :: forall r. OutOfBandId -> Agent (didcomm :: DidComm | r) -> Aff Connection
waitForConnection oobId a = awaitEvent current \done ->
  onStateChanged (\{ connection: c } -> when (ready c) (done c)) a
  where
  ready c = c.outOfBandId == pure oobId && c.state == Completed
  current = find ready <$> (toAffE (runEffectFn2 findAllByOutOfBandIdImpl a oobId) >>= decodeAff "Array Connection")
