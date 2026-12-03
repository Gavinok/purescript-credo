module Credo.DidComm.ProofState
  ( ProofState(..)
  , proofStateToString
  , proofStateFromString
  , knownProofStates
  , isFinal
  )
  where

import Prelude

import Data.Generic.Rep (class Generic)
import Data.Show.Generic (genericShow)
import Yoga.JSON (class ReadForeign, class WriteForeign, readImpl, writeImpl)

data ProofState
  = ProposalSent
  | ProposalReceived
  | RequestSent
  | RequestReceived
  | PresentationSent
  | PresentationReceived
  | Declined
  | Abandoned
  | Done
  | UnknownProofState String

derive instance Eq ProofState
derive instance Ord ProofState
derive instance Generic ProofState _
instance Show ProofState where
  show = genericShow

proofStateFromString :: String -> ProofState
proofStateFromString = case _ of
  "proposal-sent" -> ProposalSent
  "proposal-received" -> ProposalReceived
  "request-sent" -> RequestSent
  "request-received" -> RequestReceived
  "presentation-sent" -> PresentationSent
  "presentation-received" -> PresentationReceived
  "declined" -> Declined
  "abandoned" -> Abandoned
  "done" -> Done
  s -> UnknownProofState s

proofStateToString :: ProofState -> String
proofStateToString = case _ of
  ProposalSent -> "proposal-sent"
  ProposalReceived -> "proposal-received"
  RequestSent -> "request-sent"
  RequestReceived -> "request-received"
  PresentationSent -> "presentation-sent"
  PresentationReceived -> "presentation-received"
  Declined -> "declined"
  Abandoned -> "abandoned"
  Done -> "done"
  UnknownProofState s -> s

instance ReadForeign ProofState where
  readImpl = map proofStateFromString <<< readImpl

instance WriteForeign ProofState where
  writeImpl = writeImpl <<< proofStateToString

-- | Every state Credo defines. Used by tests to check codecs against the Credo enum.
knownProofStates :: Array ProofState
knownProofStates =
  [ ProposalSent
  , ProposalReceived
  , RequestSent
  , RequestReceived
  , PresentationSent
  , PresentationReceived
  , Declined
  , Abandoned
  , Done
  ]

-- | No further transitions expected (from the verifier's point of view).
-- | `UnknownProofState` is deliberately *not* final: a state we cannot interpret must not end a wait early.
isFinal :: ProofState -> Boolean
isFinal = case _ of
  Done -> true
  Declined -> true
  Abandoned -> true
  ProposalSent -> false
  ProposalReceived -> false
  RequestSent -> false
  RequestReceived -> false
  PresentationSent -> false
  PresentationReceived -> false
  UnknownProofState _ -> false
