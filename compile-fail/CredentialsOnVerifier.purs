-- expect: CannotUnify
-- mentions: credentials
-- Credential offers need `credentials :: Credentials` in the agent row; a verifier has `proofs` instead.
module CompileFail.CredentialsOnVerifier where

import Prelude

import Credo.Agent (VerifierAgent)
import Credo.DidComm.Credentials as Credentials
import Credo.Types (CredentialExchangeId(..))
import Effect.Aff (Aff)

f :: VerifierAgent -> Aff Unit
f agent = void (Credentials.findById (CredentialExchangeId "x") agent)
