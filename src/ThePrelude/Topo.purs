-- | Build the prelude's import graph from the fetched module sources,
-- | sort it topologically, and assign a layer (depth from a leaf) to
-- | each module. Layer is what positions a bubble on the beeswarm's
-- | Y axis; the topo order is what reorders the manifest.
-- |
-- | Edges go from a module to its in-scope imports. So in graph terms:
-- |
-- |   sink   = no outgoing  = imports nothing in scope = a foundational
-- |                           leaf module (Type.Proxy, Data.Boolean…)
-- |   source = no incoming  = nothing in scope imports it = a downstream
-- |                           terminal module (Data.Monoid.Additive…)
-- |
-- | We want the article stream and the beeswarm to read leaves-first.
-- | hylograph-graph's `topologicalSort` returns sources-first, so we
-- | reverse it. `heights` measures distance from a sink, which gives
-- | leaves layer 0 and downstream modules higher layers — exactly the
-- | "depth from foundational" axis the beeswarm wants.
module ThePrelude.Topo
  ( parseImports
  , buildDAG
  , topoOrder
  , layerOf
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Foldable (foldl)
import Data.Graph.Weighted (WeightedDigraph, fromEdges)
import Data.Graph.Weighted.DAG (DAG, fromWeightedDigraph, outgoing, topologicalSort, unsafeFromWeightedDigraph)
import Data.Map (Map)
import Data.Map as Map
import Data.Maybe (Maybe(..))
import Data.Set (Set)
import Data.Set as Set
import Data.String as String
import Data.String.Pattern (Pattern(..))
import Data.Tuple (Tuple(..))

-- ----------------------------------------------------------------------------
-- Import parsing

-- | Parse `import X` lines from a module's source. Returns the imported
-- | module names without their import lists or aliases — just the bare
-- | dotted module name.
parseImports :: String -> Array String
parseImports src =
  String.split (Pattern "\n") src # Array.mapMaybe parseImportLine

parseImportLine :: String -> Maybe String
parseImportLine raw = do
  rest <- String.stripPrefix (Pattern "import ") (String.trim raw)
  -- PureScript doesn't have Haskell's `qualified`, but be defensive.
  let rest' = case String.stripPrefix (Pattern "qualified ") rest of
        Just s  -> s
        Nothing -> rest
  pure (String.trim (takeBeforeAny rest' [" ", "("]))

takeBeforeAny :: String -> Array String -> String
takeBeforeAny s needles =
  let positions = Array.mapMaybe (\n -> String.indexOf (Pattern n) s) needles
  in case Array.head (Array.sort positions) of
    Just i  -> String.take i s
    Nothing -> s

-- ----------------------------------------------------------------------------
-- Graph construction

-- | Build a DAG of in-scope imports. Falls back to unsafe construction
-- | if the graph somehow contains a cycle — the prelude shouldn't, and
-- | we'd rather render imperfectly than fail.
buildDAG :: Set String -> Map String (Array String) -> DAG String Int
buildDAG inScope importsByModule =
  let
    es = Array.concatMap edgesFor (Map.toUnfoldable importsByModule)
    g  = fromEdges es :: WeightedDigraph String Int
  in
    case fromWeightedDigraph g of
      Right dag -> dag
      Left _    -> unsafeFromWeightedDigraph g
  where
  edgesFor (Tuple mod imports) =
    imports
      # Array.filter (_ `Set.member` inScope)
      # map (\dep -> { source: mod, target: dep, weight: 1 })

-- ----------------------------------------------------------------------------
-- Public algorithms

-- | Modules in topological order, leaves first. hylograph-graph's
-- | `topologicalSort` returns sources-first; we reverse so the article
-- | stream begins with foundational leaves and ends at the umbrella.
topoOrder :: DAG String Int -> Array String
topoOrder = Array.reverse <<< topologicalSort

-- | Map module → layer, using longest-path layering (= true depth in
-- | the import DAG). For each module, layer = 1 + max(layer of each
-- | dep), with sink leaves at layer 0.
-- |
-- | hylograph-graph ships `heights` and `depths`, but both are BFS
-- | *shortest*-path distances. For a topographic profile we want the
-- | *longest* path (a module that takes a long route through chained
-- | abstractions should sit further from the leaves than one that
-- | takes a short route). That's not in hylograph-graph, so we fold
-- | over the topo order ourselves — small, but with the right meaning.
-- |
-- | Iteration order matters: hylograph's `topologicalSort` returns
-- | sources-first, so we reverse to get sinks-first. By the time we
-- | process a module, all its outgoing edges (its deps) have already
-- | been assigned a layer in the accumulator.
layerOf :: DAG String Int -> Map String Int
layerOf dag = foldl step Map.empty (Array.reverse (topologicalSort dag))
  where
  step acc mod =
    let
      deps = map _.target (outgoing mod dag)
      depLayers = Array.mapMaybe (\d -> Map.lookup d acc) deps
      myLayer = if Array.null depLayers
                  then 0
                  else 1 + foldl max 0 depLayers
    in
      Map.insert mod myLayer acc
