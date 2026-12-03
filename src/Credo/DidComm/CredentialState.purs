module Credo.DidComm.CredentialState
  ( CredentialState(..)
  , credentialStateToString
  , credentialStateFromString
  , knownCredentialStates
  , isFinal
  )
  where

import Prelude

import Data.Generic.Rep (class Generic)
import Data.Show.Generic (genericShow)
import Yoga.JSON (class ReadForeign, class WriteForeign, readImpl, writeImpl)

data CredentialState
  = ProposalSent
  | ProposalReceived
  | OfferSent
  | OfferReceived
  | Declined
  | RequestSent
  | RequestReceived
  | CredentialIssued
  | CredentialReceived
  | Done
  | Abandoned
  | UnknownCredentialState String

derive instance Eq CredentialState
derive instance Ord CredentialState
derive instance Generic CredentialState _
instance Show CredentialState where
  show = genericShow

credentialStateFromString :: String -> CredentialState
credentialStateFromString = case _ of
  "proposal-sent" -> ProposalSent
  "proposal-received" -> ProposalReceived
  "offer-sent" -> OfferSent
  "offer-received" -> OfferReceived
  "declined" -> Declined
  "request-sent" -> RequestSent
  "request-received" -> RequestReceived
  "credential-issued" -> CredentialIssued
  "credential-received" -> CredentialReceived
  "done" -> Done
  "abandoned" -> Abandoned
  s -> UnknownCredentialState s

credentialStateToString :: CredentialState -> String
credentialStateToString = case _ of
  ProposalSent -> "proposal-sent"
  ProposalReceived -> "proposal-received"
  OfferSent -> "offer-sent"
  OfferReceived -> "offer-received"
  Declined -> "declined"
  RequestSent -> "request-sent"
  RequestReceived -> "request-received"
  CredentialIssued -> "credential-issued"
  CredentialReceived -> "credential-received"
  Done -> "done"
  Abandoned -> "abandoned"
  UnknownCredentialState s -> s

instance ReadForeign CredentialState where
  readImpl = map credentialStateFromString <<< readImpl

instance WriteForeign CredentialState where
  writeImpl = writeImpl <<< credentialStateToString

knownCredentialStates :: Array CredentialState
knownCredentialStates =
  [ ProposalSent
  , ProposalReceived
  , OfferSent
  , OfferReceived
  , Declined
  , RequestSent
  , RequestReceived
  , CredentialIssued
  , CredentialReceived
  , Done
  , Abandoned
  ]

-- | No further transitions expected. `UnknownCredentialState` is not final (never end a wait early).
isFinal :: CredentialState -> Boolean
isFinal = case _ of
  Done -> true
  Declined -> true
  Abandoned -> true
  ProposalSent -> false
  ProposalReceived -> false
  OfferSent -> false
  OfferReceived -> false
  RequestSent -> false
  RequestReceived -> false
  CredentialIssued -> false
  CredentialReceived -> false
  UnknownCredentialState _ -> false
