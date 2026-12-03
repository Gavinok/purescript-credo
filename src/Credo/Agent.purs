-- | Construct and run Credo agents for AnonCreds over DIDComm, backed by Askar:
-- | a verifier (Present Proof V1 + V2) or an issuer (Issue Credential V1 + V2),
-- | both speaking the `hlindy` and `anoncreds` formats.
module Credo.Agent
  ( Agent
  , DidComm
  , AnonCreds
  , Proofs
  , Credentials
  , VerifierAgent
  , IssuerAgent
  , AnonCredsRegistry
  , AutoAcceptProof
  , autoAcceptAlways
  , autoAcceptContentApproved
  , autoAcceptNever
  , IndyNetwork
  , AutoAcceptCredential
  , autoAcceptCredentialAlways
  , autoAcceptCredentialContentApproved
  , autoAcceptCredentialNever
  , AgentOptions
  , makeVerifierAgent
  , makeIssuerAgent
  , shortInvitationUrl
  , initialize
  , shutdown
  )
  where

import Prelude

import Credo.Types (OutOfBandId(..), Url(..))
import Data.Maybe (fromMaybe)
import Data.String (Pattern(..), stripSuffix)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, runEffectFn1)
import Prim.Row (class Union)
import Promise (Promise)
import Promise.Aff (toAffE)

-- | A Credo agent. The row tracks which modules are enabled, so functions demand what they use,
-- | e.g. proof requests need `proofs :: Proofs` and credential offers need `credentials :: Credentials`.
-- | Calling a proof function on an `IssuerAgent` is a type error rather than a runtime failure.
foreign import data Agent :: Row Type -> Type

data DidComm
data AnonCreds
data Proofs
data Credentials

type VerifierAgent = Agent (didcomm :: DidComm, anoncreds :: AnonCreds, proofs :: Proofs)
type IssuerAgent = Agent (didcomm :: DidComm, anoncreds :: AnonCreds, credentials :: Credentials)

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

-- | When to auto-accept credential requests / acks. Default `autoAcceptCredentialContentApproved`.
newtype AutoAcceptCredential = AutoAcceptCredential String

autoAcceptCredentialAlways :: AutoAcceptCredential
autoAcceptCredentialAlways = AutoAcceptCredential "always"

autoAcceptCredentialContentApproved :: AutoAcceptCredential
autoAcceptCredentialContentApproved = AutoAcceptCredential "contentApproved"

autoAcceptCredentialNever :: AutoAcceptCredential
autoAcceptCredentialNever = AutoAcceptCredential "never"

-- | An Indy ledger. `indyNamespace` e.g. `"bcovrin:test"`, `"candy:test"`.
type IndyNetwork =
  { indyNamespace :: String, genesisTransactions :: String, isProduction :: Boolean }

-- | Optional fields of `makeVerifierAgent` / `makeIssuerAgent`.
-- | `autoAcceptProofs` only affects verifiers, `autoAcceptCredentials` only issuers.
type AgentOptions =
  ( inMemory :: Boolean
  , ledgers :: Array IndyNetwork
  , registries :: Array AnonCredsRegistry
  , autoAcceptProofs :: AutoAcceptProof
  , autoAcceptCredentials :: AutoAcceptCredential
  )

type AgentConfig opts =
  { storeId :: String, storeKey :: String, endpoints :: Array String, inboundPort :: Int | opts }

foreign import makeVerifierAgentImpl :: forall r. EffectFn1 { | r } VerifierAgent
foreign import makeIssuerAgentImpl :: forall r. EffectFn1 { | r } IssuerAgent
foreign import initializeImpl :: forall m. EffectFn1 (Agent m) (Promise Unit)
foreign import shutdownImpl :: forall m. EffectFn1 (Agent m) (Promise Unit)

-- | Build (but don't start) a verifier. At least one of `ledgers` / `registries` must be non-empty.
-- | `endpoints` are the public URLs peers use to reach `inboundPort`.
makeVerifierAgent ::
  forall opts opts_. Union opts opts_ AgentOptions => AgentConfig opts -> Effect VerifierAgent
makeVerifierAgent = runEffectFn1 makeVerifierAgentImpl

-- | Build (but don't start) an issuer. Same configuration as `makeVerifierAgent`. To write schemas and
-- | credential definitions to an Indy ledger, pass that ledger in `ledgers` (see `Credo.AnonCreds.Issuer`).
makeIssuerAgent ::
  forall opts opts_. Union opts opts_ AgentOptions => AgentConfig opts -> Effect IssuerAgent
makeIssuerAgent = runEffectFn1 makeIssuerAgentImpl

foreign import invitationPath :: String

-- | Every agent serves its out-of-band invitations as JSON at `<endpoint>/invitations/<id>` on its DIDComm port.
-- | Use this short URL for QR codes when the invitation itself is too large (e.g. it carries a credential offer);
-- | wallets fetch it with `Accept: application/json`.
shortInvitationUrl :: String -> OutOfBandId -> Url
shortInvitationUrl domain (OutOfBandId id) = Url (trimEnd domain <> invitationPath <> id)
  where
  trimEnd d = fromMaybe d (stripSuffix (Pattern "/") d)

initialize :: forall m. Agent m -> Aff Unit
initialize = toAffE <<< runEffectFn1 initializeImpl

shutdown :: forall m. Agent m -> Aff Unit
shutdown = toAffE <<< runEffectFn1 shutdownImpl
