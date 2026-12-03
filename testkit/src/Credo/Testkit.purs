-- | Plain-Credo issuer + holder (no PureScript) to exercise verifiers against a reference implementation.
module Credo.Testkit
  ( Peer
  , Setup
  , makeRegistry
  , setupHolder
  , respondToRequests
  , receiveInvitationUrl
  , shutdownPeer
  , makeHolder
  , holderCredentials
  , credentialStateValues
  , proofStateValues
  , didExchangeStateValues
  )
  where

import Prelude

import Credo.Agent (AnonCredsRegistry)
import Credo.Types (CredDefId, SchemaId, Url)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, EffectFn2, runEffectFn1, runEffectFn2)
import Foreign.Object (Object)
import Promise (Promise)
import Promise.Aff (toAffE)

-- | A plain-Credo agent driven from JS.
foreign import data Peer :: Type

type Setup = { issuer :: Peer, holder :: Peer, schemaId :: SchemaId, credDefId :: CredDefId }

foreign import makeRegistry :: Effect AnonCredsRegistry
foreign import setupHolderImpl ::
  EffectFn1
    { registry :: AnonCredsRegistry
    , issuerPort :: Int
    , holderPort :: Int
    , attributes :: Object String
    }
    (Promise Setup)

foreign import respondToRequestsImpl :: EffectFn2 Peer Boolean (Effect Unit)
foreign import receiveInvitationUrlImpl :: EffectFn2 Peer Url (Promise Unit)
foreign import shutdownImpl :: EffectFn1 Peer (Promise Unit)
foreign import makeHolderImpl ::
  EffectFn1 { registry :: AnonCredsRegistry, port :: Int } (Promise Peer)
foreign import credentialsImpl ::
  EffectFn1
    Peer
    (Promise (Array { credentialDefinitionId :: CredDefId, attributes :: Object String }))

foreign import credentialStateValues :: Array String
foreign import proofStateValues :: Array String
foreign import didExchangeStateValues :: Array String

setupHolder ::
  { registry :: AnonCredsRegistry
  , issuerPort :: Int
  , holderPort :: Int
  , attributes :: Object String
  } -> Aff Setup
setupHolder = toAffE <<< runEffectFn1 setupHolderImpl

-- | Holder presents (`true`) or declines (`false`) every request until unsubscribed.
respondToRequests :: Boolean -> Peer -> Effect (Effect Unit)
respondToRequests present p = runEffectFn2 respondToRequestsImpl p present

receiveInvitationUrl :: Url -> Peer -> Aff Unit
receiveInvitationUrl url p = toAffE $ runEffectFn2 receiveInvitationUrlImpl p url

shutdownPeer :: Peer -> Aff Unit
shutdownPeer = toAffE <<< runEffectFn1 shutdownImpl

-- | A holder with no credentials that accepts every credential offer.
makeHolder :: { registry :: AnonCredsRegistry, port :: Int } -> Aff Peer
makeHolder = toAffE <<< runEffectFn1 makeHolderImpl

holderCredentials ::
  Peer -> Aff (Array { credentialDefinitionId :: CredDefId, attributes :: Object String })
holderCredentials = toAffE <<< runEffectFn1 credentialsImpl
