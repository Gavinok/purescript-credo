module Web.Qr (QrDataUrl(..), toDataUrl) where

import Prelude

import Credo.Types (Url(..))
import Data.Newtype (class Newtype)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, runEffectFn1)
import Promise (Promise)
import Promise.Aff (toAffE)

-- | A PNG of a QR code, as a `data:` URL usable in `<img src>`.
newtype QrDataUrl = QrDataUrl String

derive instance Newtype QrDataUrl _

foreign import toDataUrlImpl :: EffectFn1 String (Promise String)

toDataUrl :: Url -> Aff QrDataUrl
toDataUrl (Url url) = QrDataUrl <$> toAffE (runEffectFn1 toDataUrlImpl url)
