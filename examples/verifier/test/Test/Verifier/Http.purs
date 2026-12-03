module Test.Verifier.Http (request) where

import Prelude

import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn2, runEffectFn2)
import Foreign (Foreign)
import Promise (Promise)
import Promise.Aff (toAffE)

foreign import requestImpl :: EffectFn2 String String (Promise { status :: Int, body :: Foreign })

request :: String -> String -> Aff { status :: Int, body :: Foreign }
request method url = toAffE (runEffectFn2 requestImpl method url)
