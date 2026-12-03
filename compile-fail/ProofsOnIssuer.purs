-- expect: CannotUnify
-- mentions: proofs
-- Proof functions need `proofs :: Proofs` in the agent row; an issuer has `credentials` instead.
module CompileFail.ProofsOnIssuer where

import Prelude

import Credo.Agent (IssuerAgent)
import Credo.DidComm.Proofs as Proofs
import Credo.Types (ProofExchangeId(..))
import Effect.Aff (Aff)

f :: IssuerAgent -> Aff Unit
f agent = void (Proofs.findById (ProofExchangeId "x") agent)
