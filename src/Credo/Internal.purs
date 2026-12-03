module Credo.Internal (decodeOrThrow, decodeAff, awaitEvent) where

import Prelude

import Data.Either (Either(..), either)
import Data.Maybe (Maybe, maybe)
import Effect (Effect)
import Effect.Aff (Aff, effectCanceler, makeAff, runAff_)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Effect.Ref as Ref
import Foreign (Foreign)
import Yoga.JSON (class ReadForeign, read)

-- | Decode a value produced by our own FFI. Failure means the bindings are out of sync with Credo.
decodeOrThrow :: forall a. ReadForeign a => String -> Foreign -> Effect a
decodeOrThrow what =
  read >>> either (\e -> throw ("credo: cannot decode " <> what <> ": " <> show e)) pure

decodeAff :: forall a. ReadForeign a => String -> Foreign -> Aff a
decodeAff what = liftEffect <<< decodeOrThrow what

-- | Resolve with the first value either already available (`current`) or emitted by `subscribe`.
-- | Subscribes before checking `current`, so nothing is missed; unsubscribes when done or cancelled.
awaitEvent :: forall a. Aff (Maybe a) -> ((a -> Effect Unit) -> Effect (Effect Unit)) -> Aff a
awaitEvent current subscribe = makeAff \k -> do
  done <- Ref.new false
  unsubRef <- Ref.new $ pure unit
  let
    finish r = do
      already <- Ref.modify' (\d -> { state: true, value: d }) done
      unless already do
        join $ Ref.read unsubRef
        k r
  unsub <- subscribe $ finish <<< Right
  Ref.write unsub unsubRef
  whenM (Ref.read done) unsub
  runAff_ (either (finish <<< Left) $ maybe (pure unit) (finish <<< Right)) current
  pure $ effectCanceler unsub
