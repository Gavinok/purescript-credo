module Credo.DidComm.DidExchangeState
  ( DidExchangeState(..)
  , didExchangeStateFromString
  , knownDidExchangeStates
  )
  where

import Prelude

import Data.Generic.Rep (class Generic)
import Data.Show.Generic (genericShow)
import Yoga.JSON (class ReadForeign, readImpl)

data DidExchangeState
  = Start
  | InvitationSent
  | InvitationReceived
  | RequestSent
  | RequestReceived
  | ResponseSent
  | ResponseReceived
  | Abandoned
  | Completed
  | UnknownDidExchangeState String

derive instance Eq DidExchangeState
derive instance Ord DidExchangeState
derive instance Generic DidExchangeState _
instance Show DidExchangeState where
  show = genericShow

didExchangeStateFromString :: String -> DidExchangeState
didExchangeStateFromString = case _ of
  "start" -> Start
  "invitation-sent" -> InvitationSent
  "invitation-received" -> InvitationReceived
  "request-sent" -> RequestSent
  "request-received" -> RequestReceived
  "response-sent" -> ResponseSent
  "response-received" -> ResponseReceived
  "abandoned" -> Abandoned
  "completed" -> Completed
  s -> UnknownDidExchangeState s

instance ReadForeign DidExchangeState where
  readImpl = map didExchangeStateFromString <<< readImpl

knownDidExchangeStates :: Array DidExchangeState
knownDidExchangeStates =
  [ Start
  , InvitationSent
  , InvitationReceived
  , RequestSent
  , RequestReceived
  , ResponseSent
  , ResponseReceived
  , Abandoned
  , Completed
  ]
