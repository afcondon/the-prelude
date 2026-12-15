-- | The book page is assembled as one big HTML string and written into
-- | the document once, rather than being driven by a Halogen component.
-- |
-- | This is the app's own escape hatch, not Specimen's: `Specimen.Render`
-- | produces typed Halogen HTML, and `renderDocumentHtml` serialises it.
-- | When The Prelude is ported to Halogen (so the beeswarm and the
-- | articles share one component tree) this module goes away.
module ThePrelude.Mount
  ( setHtml
  ) where

import Prelude
import Effect (Effect)

foreign import setHtml :: String -> String -> Effect Unit
