-- expect: CannotUnify
-- mentions: ledger
-- `makeVerifierAgent` only accepts the optional fields listed in `AgentOptions`.
module CompileFail.UnknownAgentOption where

import Credo.Agent (VerifierAgent, makeVerifierAgent)
import Effect (Effect)

f :: Effect VerifierAgent
f = makeVerifierAgent { storeId: "s", storeKey: "k", endpoints: [], inboundPort: 1, ledger: "oops" }
