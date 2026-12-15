-- | Entry point for The Prelude — the PureScript Prelude rendered as a
-- | single typeset book. Fetches every module's source in parallel,
-- | parses imports → builds the dependency graph → topologically sorts
-- | → assigns each module a layer (depth from a leaf) → renders each
-- | through Specimen's pipeline. The article stream is in topo order;
-- | a static SVG beeswarm in the left margin mirrors the same order
-- | and gradient.
module ThePrelude.Main where

import Prelude

import Control.Parallel (parTraverse)
import Data.Array as Array
import Data.Either (Either(..))
import Data.Map (Map)
import Data.Map as Map
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.Set as Set
import Data.String as String
import Data.String.Pattern (Pattern(..))
import Data.Tuple (Tuple(..))
import Effect (Effect)
import Effect.Aff (Aff, launchAff_, try)
import Effect.Class (liftEffect)
import Effect.Console (log)

import Specimen.Block (extractBlocks)
import Specimen.Preprocess (glyphify)
import Specimen.Render (renderDocumentHtml, NoteCard)
import Specimen.Source (fetchText)

import ThePrelude.Beeswarm as Beeswarm
import ThePrelude.Mount (setHtml)
import ThePrelude.Topo (buildDAG, layerOf, parseImports, topoOrder)

-- | One module to be rendered.
type Entry = { moduleName :: String, package :: String }

-- | A module fully resolved: its raw source, its margin notes (if any),
-- | its layer in the import graph, the accent assigned by its position
-- | in the topo order. Notes are merged across all configured commentary
-- | tracks: each symbol-key maps to an array of cards, one per author
-- | that has written commentary on that symbol.
type Resolved =
  { moduleName :: String
  , package    :: String
  , source     :: String
  , notes      :: Map String (Array NoteCard)
  , layer      :: Int
  , accent     :: String
  }

-- | A commentary track: a directory under `public/commentary/<slug>/`
-- | with one markdown file per module. The display name is what's
-- | shown on the chip in the right margin.
type CommentaryTrack = { slug :: String, displayName :: String }

-- | Configured commentary tracks. The right margin shows one chip per
-- | track that has commentary on the current symbol; click a chip and
-- | the corresponding panel expands in the middle column. This is the
-- | swappable-tracks idea made concrete — multiple voices coexist on
-- | the same page rather than being collapsed into a single edited
-- | voice.
commentaryTracks :: Array CommentaryTrack
commentaryTracks =
  [ { slug: "afc", displayName: "AFC" }
  ]

main :: Effect Unit
main = launchAff_ do
  liftEffect (log ("[ThePrelude] fetching " <> show (Array.length manifest) <> " modules"))
  fetched <- parTraverse fetchEntry manifest
  let
    -- Strip `import Prelude` from every module's imports before building
    -- the DAG. Many small modules (Data.Monoid.Additive, Data.Eq.Generic,
    -- etc.) reach for `Prelude` as a convenience even though they're
    -- structurally tiny utilities. Counting it as an edge sets their
    -- depth = depth(Prelude) + 1 and parks them below the umbrella in
    -- the beeswarm — a layering artifact, not a meaning. Treating
    -- `Prelude` as a no-op edge collapses them onto the leaves where
    -- they belong. (project 196 note 202.)
    imports = Map.fromFoldable
      (map (\f -> Tuple f.moduleName
                        (Array.filter (_ /= "Prelude") (parseImports f.source)))
           fetched)
    inScope = Set.fromFoldable (map _.moduleName manifest)
    dag     = buildDAG inScope imports
    layers  = layerOf dag
    -- Walk the topo order, then re-sort by layer so all layer-0 modules
    -- come first, then layer-1, etc. The reading order then matches the
    -- beeswarm top-to-bottom: as you scroll articles, the active bubble
    -- walks down the column. Without this re-sort a topological
    -- linearization can interleave a mid-layer module between two
    -- leaves, so e.g. Control.Semigroupoid (a layer-0 leaf) ends up
    -- somewhere in the middle of the article stream. Array.sortWith is
    -- stable so within a layer we preserve the topo position.
    order   = Array.sortWith (\m -> fromMaybe 0 (Map.lookup m layers))
                             (topoOrder dag)
    resolved = orderResolved order layers fetched
    bubbles  = map toBubble resolved
    articles = map renderOne resolved
    bookHtml = wrapBook articles
  liftEffect do
    -- Static chrome first — this creates the empty #beeswarm container
    -- that the simulation will mount into.
    setHtml "#book" bookHtml
    -- Then start the force simulation. Mounts an SVG into #beeswarm,
    -- subscribes to ticks, packs bubbles by collide+positionY+positionX.
    Beeswarm.start "#beeswarm" bubbles
    log ("[ThePrelude] rendered " <> show (Array.length resolved) <> " modules in topo order")

-- | Fetch one module's source plus its commentary notes from every
-- | configured track. Each track's commentary file is optional — a
-- | 404 is silently treated as "no notes for this module / this
-- | track". Tracks are fetched in parallel.
fetchEntry :: Entry -> Aff
  { moduleName :: String
  , package    :: String
  , source     :: String
  , notes      :: Map String (Array NoteCard)
  }
fetchEntry { moduleName, package } = do
  source <- fetchText ("examples/" <> moduleName <> ".purs")
  perTrack <- parTraverse (fetchTrackFor moduleName) commentaryTracks
  pure { moduleName, package, source, notes: mergeTrackNotes perTrack }

fetchTrackFor :: String -> CommentaryTrack
              -> Aff { track :: CommentaryTrack, sections :: Map String String }
fetchTrackFor moduleName track = do
  txt <- fetchTextOrEmpty
    ("commentary/" <> track.slug <> "/" <> moduleName <> ".md")
  pure { track, sections: parseNotesSections txt }

-- | Like `fetchText` but returns "" instead of throwing on non-OK
-- | responses. Used for the optional commentary file.
fetchTextOrEmpty :: String -> Aff String
fetchTextOrEmpty url = do
  res <- try (fetchText url)
  pure (case res of
    Left _  -> ""
    Right s -> s)

-- | Parse a commentary markdown file into a symbol → body map. Sections
-- | are introduced by `## <key>` headings; everything between two such
-- | headings (or to EOF) is the body for that key. Lines before the
-- | first `## ` heading are ignored — that's where a `# ModuleName`
-- | header or a brief preamble can live.
parseNotesSections :: String -> Map String String
parseNotesSections src =
  collect Map.empty Nothing [] (String.split (Pattern "\n") src)
  where
  collect acc cur body xs = case Array.uncons xs of
    Nothing -> flush acc cur body
    Just { head, tail } -> case String.stripPrefix (Pattern "## ") head of
      Just key -> collect (flush acc cur body) (Just (String.trim key)) [] tail
      Nothing  -> collect acc cur (Array.snoc body head) tail

  flush acc cur body = case cur of
    Nothing  -> acc
    Just key -> Map.insert key (String.trim (String.joinWith "\n" body)) acc

-- | Merge per-track section maps into a single symbol-keyed map of
-- | author cards. Track order in `commentaryTracks` becomes left-to-right
-- | order of chips in the margin.
mergeTrackNotes
  :: Array { track :: CommentaryTrack, sections :: Map String String }
  -> Map String (Array NoteCard)
mergeTrackNotes tracks =
  Array.foldl absorb Map.empty tracks
  where
  absorb acc { track, sections } =
    Array.foldl (addEntry track) acc
      (Map.toUnfoldable sections :: Array (Tuple String String))

  addEntry track acc (Tuple key body) =
    let card = { authorSlug: track.slug, authorName: track.displayName, body }
    in Map.alter (Just <<< maybe [card] (\cs -> Array.snoc cs card)) key acc

-- | Reorder the fetched modules into topo order, attach each module's
-- | layer (from `computeLayers`) and accent (from its position).
orderResolved
  :: Array String
  -> Map String Int
  -> Array { moduleName :: String, package :: String, source :: String, notes :: Map String (Array NoteCard) }
  -> Array Resolved
orderResolved order layers fetched =
  let
    bySource = Map.fromFoldable (map (\f -> Tuple f.moduleName f) fetched)
    total = Array.length order
  in
    Array.mapWithIndex
      (\i mod ->
        let
          base = case Map.lookup mod bySource of
            Just b  -> b
            Nothing -> { moduleName: mod, package: "", source: "", notes: Map.empty }
          layer = fromMaybe 0 (Map.lookup mod layers)
        in
          { moduleName: base.moduleName
          , package:    base.package
          , source:     base.source
          , notes:      base.notes
          , layer:      layer
          , accent:     accentFor total i
          })
      order

-- | Render a Resolved as a `.book-module` div with stable id (so the
-- | inline JS can pair it with its bubble) and inline `--accent`.
renderOne :: Resolved -> String
renderOne r =
  let
    article = renderDocumentHtml
      { moduleSlug: r.moduleName
      , source:     r.package
      , blocks:     extractBlocks (glyphify r.source)
      , notes:      r.notes
      , foreignSidecar: Nothing
      }
  in
       "<div class=\"book-module\""
    <> " id=\"mod-" <> Beeswarm.slugify r.moduleName <> "\""
    <> " data-module=\"" <> r.moduleName <> "\""
    <> " style=\"--accent: " <> r.accent <> "\">"
    <> article
    <> "</div>"

-- | Reduce a Resolved to the data the beeswarm needs.
toBubble :: Resolved -> Beeswarm.Bubble
toBubble r =
  { moduleName: r.moduleName
  , layer:      r.layer
  , loc:        countNonBlankLines r.source
  , accent:     r.accent
  }

-- | Approximate "lines of code" — non-blank source lines. Good enough
-- | as a bubble-radius signal; isn't trying to be a real LOC metric.
countNonBlankLines :: String -> Int
countNonBlankLines src =
  Array.length (Array.filter (\l -> String.trim l /= "")
                  (String.split (Pattern "\n") src))

-- | Spread hues across 0–300° (skipping the wrap back to red), with
-- | fixed S/L matching the original brick-red accent (#b03a2e ≈
-- | hsl(7, 58%, 43%)) so the gradient stays grounded in the same
-- | restrained palette as the rest of the typography.
accentFor :: Int -> Int -> String
accentFor total i =
  let
    hue = if total <= 1 then 0 else (i * 300) `div` (total - 1)
  in
    "hsl(" <> show hue <> ", 58%, 43%)"

wrapBook :: Array String -> String
wrapBook articles =
  "<aside id=\"beeswarm\" class=\"beeswarm\"></aside>"
    <> "<header class=\"book-head\">"
    <> "<div class=\"book-kicker\">PureScript</div>"
    <> "<h1 class=\"book-title\">The Prelude</h1>"
    <> "<p class=\"book-deck\">A typeset reading of every module in purescript-prelude. "
    <> show (Array.length articles)
    <> " modules in topological order — leaves first, the umbrella module last.</p>"
    <> "</header>"
    <> "<div class=\"book-body\">"
    <> String.joinWith "" articles
    <> "</div>"

-- | Hand-authored manifest. Order doesn't matter — Topo sorts at runtime.
manifest :: Array Entry
manifest =
  [ { moduleName: "Control.Applicative",        package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Control.Apply",              package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Control.Bind",               package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Control.Category",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Control.Monad",              package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Control.Semigroupoid",       package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Boolean",               package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.BooleanAlgebra",        package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Bounded",               package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Bounded.Generic",       package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.CommutativeRing",       package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.DivisionRing",          package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Eq",                    package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Eq.Generic",            package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.EuclideanRing",         package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Field",                 package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Function",              package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Functor",               package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Generic.Rep",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.HeytingAlgebra",        package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.HeytingAlgebra.Generic",package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid",                package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Additive",       package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Conj",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Disj",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Dual",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Endo",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Generic",        package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Monoid.Multiplicative", package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.NaturalTransformation", package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Ord",                   package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Ord.Generic",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Ordering",              package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Reflectable",           package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Ring",                  package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Ring.Generic",          package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Semigroup",             package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Semigroup.First",       package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Semigroup.Generic",     package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Semigroup.Last",        package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Semiring",              package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Semiring.Generic",      package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Show",                  package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Show.Generic",          package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Symbol",                package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Unit",                  package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Data.Void",                  package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Prelude",                    package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Record.Unsafe",              package: "PureScript Prelude 6.0.2" }
  , { moduleName: "Type.Proxy",                 package: "PureScript Prelude 6.0.2" }
  ]
