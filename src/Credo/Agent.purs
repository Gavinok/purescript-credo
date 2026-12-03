-- | Construct and run a Credo agent configured as an AnonCreds verifier over DIDComm
-- | (Present Proof V1 + V2, `hlindy` and `anoncreds` formats), backed by Askar.
module Credo.Agent
  ( Agent
  , DidComm
  , AnonCreds
  , VerifierAgent
  , AnonCredsRegistry
  , AutoAcceptProof
  , autoAcceptAlways
  , autoAcceptContentApproved
  , autoAcceptNever
  , IndyNetwork
  , AgentOptions
  , makeAgent
  , initialize
  , shutdown
  ) where

import Prelude

import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, runEffectFn1)
import Prim.Row (class Union)
import Promise (Promise)
import Promise.Aff (toAffE)

-- | A Credo agent. The row tracks which modules are enabled, so functions can demand e.g.
-- | `Agent (didcomm :: DidComm | r)` instead of failing at runtime.
foreign import data Agent :: Row Type -> Type

data DidComm
data AnonCreds

type VerifierAgent = Agent (didcomm :: DidComm, anoncreds :: AnonCreds)

-- | An `AnonCredsRegistry` instance built in JS (e.g. an in-memory registry for tests).
foreign import data AnonCredsRegistry :: Type

-- | When to auto-accept presentations. Default `autoAcceptContentApproved`.
newtype AutoAcceptProof = AutoAcceptProof String

autoAcceptAlways :: AutoAcceptProof
autoAcceptAlways = AutoAcceptProof "always"

autoAcceptContentApproved :: AutoAcceptProof
autoAcceptContentApproved = AutoAcceptProof "contentApproved"

autoAcceptNever :: AutoAcceptProof
autoAcceptNever = AutoAcceptProof "never"

-- | An Indy ledger. `indyNamespace` e.g. `"bcovrin:test"`, `"candy:test"`.
type IndyNetwork = { indyNamespace :: String, genesisTransactions :: String, isProduction :: Boolean }

-- | Optional fields of `makeAgent`.
type AgentOptions =
  ( inMemory :: Boolean
  , ledgers :: Array IndyNetwork
  , registries :: Array AnonCredsRegistry
  , autoAcceptProofs :: AutoAcceptProof
  )

foreign import makeAgentImpl :: forall r. EffectFn1 { | r } VerifierAgent
foreign import initializeImpl :: forall m. EffectFn1 (Agent m) (Promise Unit)
foreign import shutdownImpl :: forall m. EffectFn1 (Agent m) (Promise Unit)

-- | Build (but don't start) an agent. At least one of `ledgers` / `registries` must be non-empty.
-- | `endpoints` are the public URLs peers use to reach `inboundPort`.
makeAgent ::
  forall opts opts_.
  Union opts opts_ AgentOptions =>
  { storeId :: String, storeKey :: String, endpoints :: Array String, inboundPort :: Int | opts } ->
  Effect VerifierAgent
makeAgent = runEffectFn1 makeAgentImpl

initialize :: forall m. Agent m -> Aff Unit
initialize = toAffE <<< runEffectFn1 initializeImpl

shutdown :: forall m. Agent m -> Aff Unit
shutdown = toAffE <<< runEffectFn1 shutdownImpl
