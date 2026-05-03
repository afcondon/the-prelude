-- | Entry point for The Prelude — the PureScript Prelude rendered as a
-- | single typeset book. Fetches every module's source in parallel,
-- | renders each through Specimen's pipeline, concatenates them.
-- |
-- | The module list is currently hand-authored as `manifest`; this is a
-- | stub. The eventual flow is: a build-time script reads `imports`
-- | from each .purs, builds a `Data.Graph`, runs `topologicalSort`,
-- | and writes the result back into this file (or a sibling JSON
-- | manifest).
module ThePrelude.Main where

import Prelude

import Control.Parallel (parTraverse)
import Data.Array as Array
import Data.String as String
import Effect (Effect)
import Effect.Aff (Aff, launchAff_)
import Effect.Class (liftEffect)
import Effect.Console (log)

import Specimen.Block (extractBlocks)
import Specimen.Mount (setHtml)
import Specimen.Preprocess (glyphify)
import Specimen.Render (renderDocument)
import Specimen.Source (fetchText)

-- | One module to be rendered. `moduleName` doubles as filename slug
-- | (`examples/<moduleName>.purs`) and as the heading.
type Entry = { moduleName :: String, package :: String }

-- | Stub manifest. Two foundational modules from purescript-prelude in
-- | dependency order — Semigroupoid, then Category. Replaced by the
-- | topo-sorted full prelude once the build script lands.
manifest :: Array Entry
manifest =
  [ { moduleName: "Control.Semigroupoid", package: "purescript-prelude 6.0.2" }
  , { moduleName: "Control.Category",     package: "purescript-prelude 6.0.2" }
  , { moduleName: "Data.Functor",         package: "purescript-prelude 6.0.2" }
  ]

main :: Effect Unit
main = launchAff_ do
  liftEffect (log ("[ThePrelude] fetching " <> show (Array.length manifest) <> " modules"))
  rendered <- parTraverse renderEntry manifest
  liftEffect do
    let html = wrapBook rendered
    setHtml "#book" html
    log "[ThePrelude] rendered"

-- | Fetch one module's source and render its `<article>`. Independent
-- | of the others — runs concurrently via parTraverse above.
renderEntry :: Entry -> Aff String
renderEntry { moduleName, package } = do
  src <- fetchText ("examples/" <> moduleName <> ".purs")
  pure (renderDocument
    { moduleSlug: moduleName
    , source: package
    , blocks: extractBlocks (glyphify src)
    })

-- | Wrap the per-module articles in book chrome. Index, beeswarm, and
-- | colour-coded marginalia come later — for now just a plain title and
-- | the concatenated articles.
wrapBook :: Array String -> String
wrapBook articles =
  "<header class=\"book-head\">"
    <> "<div class=\"book-kicker\">PureScript</div>"
    <> "<h1 class=\"book-title\">The Prelude</h1>"
    <> "<p class=\"book-deck\">A typeset reading of every module in purescript-prelude.</p>"
    <> "</header>"
    <> "<div class=\"book-body\">"
    <> String.joinWith "" articles
    <> "</div>"
