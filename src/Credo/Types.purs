module Credo.Types where

import Prelude

import Data.Newtype (class Newtype)
import Yoga.JSON (class ReadForeign, class WriteForeign)

newtype ConnectionId = ConnectionId String
newtype ProofExchangeId = ProofExchangeId String
newtype CredentialExchangeId = CredentialExchangeId String
newtype OutOfBandId = OutOfBandId String
newtype Url = Url String
newtype Did = Did String
newtype SchemaId = SchemaId String
newtype CredDefId = CredDefId String

derive instance Newtype ConnectionId _
derive newtype instance Eq ConnectionId
derive newtype instance Ord ConnectionId
derive newtype instance Show ConnectionId
derive newtype instance ReadForeign ConnectionId
derive newtype instance WriteForeign ConnectionId

derive instance Newtype ProofExchangeId _
derive newtype instance Eq ProofExchangeId
derive newtype instance Ord ProofExchangeId
derive newtype instance Show ProofExchangeId
derive newtype instance ReadForeign ProofExchangeId
derive newtype instance WriteForeign ProofExchangeId

derive instance Newtype CredentialExchangeId _
derive newtype instance Eq CredentialExchangeId
derive newtype instance Ord CredentialExchangeId
derive newtype instance Show CredentialExchangeId
derive newtype instance ReadForeign CredentialExchangeId
derive newtype instance WriteForeign CredentialExchangeId

derive instance Newtype OutOfBandId _
derive newtype instance Eq OutOfBandId
derive newtype instance Ord OutOfBandId
derive newtype instance Show OutOfBandId
derive newtype instance ReadForeign OutOfBandId
derive newtype instance WriteForeign OutOfBandId

derive instance Newtype Url _
derive newtype instance Eq Url
derive newtype instance Show Url
derive newtype instance ReadForeign Url
derive newtype instance WriteForeign Url

derive instance Newtype Did _
derive newtype instance Eq Did
derive newtype instance Ord Did
derive newtype instance Show Did
derive newtype instance ReadForeign Did
derive newtype instance WriteForeign Did

derive instance Newtype SchemaId _
derive newtype instance Eq SchemaId
derive newtype instance Show SchemaId
derive newtype instance ReadForeign SchemaId
derive newtype instance WriteForeign SchemaId

derive instance Newtype CredDefId _
derive newtype instance Eq CredDefId
derive newtype instance Show CredDefId
derive newtype instance ReadForeign CredDefId
derive newtype instance WriteForeign CredDefId
