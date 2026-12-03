module Credo.DidComm.State
  ( ProofState(..)
  , DidExchangeState(..)
  , proofStateToString
  , proofStateFromString
  , didExchangeStateFromString
  , isFinal
  ) where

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

-- | No further transitions expected (from the verifier's point of view).
isFinal :: ProofState -> Boolean
isFinal s = s == Done || s == Declined || s == Abandoned

data DidExchangeState
  = Start
  | InvitationSent
  | InvitationReceived
  | DidRequestSent
  | DidRequestReceived
  | ResponseSent
  | ResponseReceived
  | DidExchangeAbandoned
  | Completed
  | UnknownDidExchangeState String

derive instance Eq DidExchangeState
derive instance Generic DidExchangeState _
instance Show DidExchangeState where
  show = genericShow

didExchangeStateFromString :: String -> DidExchangeState
didExchangeStateFromString = case _ of
  "start" -> Start
  "invitation-sent" -> InvitationSent
  "invitation-received" -> InvitationReceived
  "request-sent" -> DidRequestSent
  "request-received" -> DidRequestReceived
  "response-sent" -> ResponseSent
  "response-received" -> ResponseReceived
  "abandoned" -> DidExchangeAbandoned
  "completed" -> Completed
  s -> UnknownDidExchangeState s

instance ReadForeign DidExchangeState where
  readImpl = map didExchangeStateFromString <<< readImpl
