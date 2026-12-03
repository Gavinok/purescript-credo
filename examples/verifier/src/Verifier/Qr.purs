module Verifier.Qr (toDataUrl) where

import Prelude

import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, runEffectFn1)
import Promise (Promise)
import Promise.Aff (toAffE)

foreign import toDataUrlImpl :: EffectFn1 String (Promise String)

-- | PNG data URL of a QR code for `text`.
toDataUrl :: String -> Aff String
toDataUrl = toAffE <<< runEffectFn1 toDataUrlImpl
