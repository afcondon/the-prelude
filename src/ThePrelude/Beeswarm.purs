-- | Force-directed beeswarm in the left margin. Each module is a
-- | bubble, pinned vertically to its dependency layer (top = leaves,
-- | bottom = umbrella module) and free to settle horizontally via
-- | collision. The visible shape — narrow where layers have one or
-- | two modules, wide where many sit at the same depth — is the
-- | topographic signature of the prelude's import graph.
-- |
-- | Built on `hylograph-simulation`. Three forces only:
-- |   positionY  dynamic per-node, target = layer's Y centre, strong pull
-- |   positionX  static at column centre, weak pull (gentle centring)
-- |   collide    dynamic radius (= bubble r + a small pad), strong
-- |
-- | This is the vertical analogue of Minard's AnatomyBeeswarm.
module ThePrelude.Beeswarm
  ( Bubble
  , start
  , slugify
  ) where

import Prelude

import Data.Array as Array
import Data.Foldable (foldl)
import Data.Int (toNumber)
import Data.Map (Map)
import Data.Map as Map
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Nullable as Nullable
import Data.Number (sqrt)
import Data.Set as Set
import Data.String as String
import Data.String.Pattern (Pattern(..), Replacement(..))
import Data.Traversable (traverse)
import Data.Tuple (Tuple(..))
import Effect (Effect)
import Effect.Class.Console (log)
import Effect.Ref as Ref

import Hylograph.HATS (Tree, elem, forEach, staticStr, thunkedNum, thunkedStr)
import Hylograph.HATS.InterpreterTick (rerender)
import Hylograph.Internal.Element.Types (ElementType(..))
import Hylograph.Simulation
  ( Engine(..)
  , SimulationEvent(..)
  , runSimulation
  , subscribe
  )
import Hylograph.Simulation.HATS (tickUpdate)
import Hylograph.ForceEngine.Setup
  ( setup
  , collide
  , positionX
  , positionY
  , withRadius
  , withStrength
  , withX
  , withY
  , static
  , dynamic
  , withAlphaDecay
  )
import Hylograph.ForceEngine.Simulation (SimulationNode)

-- | Input bubble — what The Prelude's Main computes per module.
type Bubble =
  { moduleName :: String  -- e.g. "Data.Monoid.Additive"
  , layer      :: Int     -- 0 = leaf
  , loc        :: Int     -- non-blank source lines
  , accent     :: String  -- "hsl(…)" cascade for the bubble fill
  }

-- | Per-node row carried by the simulation. `targetY` is what
-- | `positionY` reads each tick; the simulation manages x/y/vx/vy.
type BeeswarmNodeRow =
  ( moduleName :: String
  , layer      :: Int
  , targetY    :: Number
  , r          :: Number
  , accent     :: String
  )

type BeeswarmNode = SimulationNode BeeswarmNodeRow

type Config =
  { containerSelector :: String  -- where the SVG is mounted
  , width             :: Number  -- viewBox width (px)
  , height            :: Number  -- viewBox height (px)
  }

defaultConfig :: String -> Config
defaultConfig sel =
  { containerSelector: sel
  , width:             170.0
  , height:            640.0
  }

-- ----------------------------------------------------------------------------
-- Public API

-- | Mount the SVG container into `selector`, prepare nodes, run the
-- | simulation, subscribe to ticks. Side-effecting; the page never
-- | tears it down so we don't bother returning a cleanup handle.
start :: String -> Array Bubble -> Effect Unit
start selector bubbles = do
  let config = defaultConfig selector
  log ("[Beeswarm] mounting " <> show (Array.length bubbles) <> " bubbles into " <> selector)
  renderContainer config
  let nodes = prepareNodes config bubbles
  startSimulation config nodes

-- ----------------------------------------------------------------------------
-- Container

-- | Container SVG with a placeholder group the simulation will
-- | re-render into on every tick.
renderContainer :: Config -> Effect Unit
renderContainer config = do
  let
    halfW = config.width  / 2.0
    halfH = config.height / 2.0
    viewBox = show (-halfW) <> " " <> show (-halfH)
              <> " " <> show config.width <> " " <> show config.height
    tree :: Tree
    tree =
      elem SVG
        [ staticStr "class" "beeswarm-svg"
        , staticStr "viewBox" viewBox
        , staticStr "width" "100%"
        , staticStr "height" "100%"
        , staticStr "preserveAspectRatio" "xMidYMid meet"
        ]
        [ elem Group
            [ staticStr "id" "beeswarm-nodes"
            , staticStr "class" "beeswarm-nodes"
            ]
            []
        ]
  _ <- rerender config.containerSelector tree
  pure unit

-- ----------------------------------------------------------------------------
-- Node preparation

-- | Compute a per-node target Y from its layer. Layers stack from top
-- | (layer 0 = leaves) to bottom (max layer = umbrella module). Layer
-- | spacing is uniform — variable per-layer height (sqrt of count) is
-- | a refinement we can add later.
prepareNodes :: Config -> Array Bubble -> Array BeeswarmNode
prepareNodes config bubbles =
  let
    halfH = config.height / 2.0
    topPad = 20.0
    bottomPad = 20.0
    layers = sortedLayers bubbles
    layerYs = computeLayerYs (-halfH + topPad) (halfH - bottomPad) layers
  in
    Array.mapWithIndex (toNode layerYs) bubbles
  where
  toNode layerYs i b =
    let
      targetY = fromMaybe 0.0 (Map.lookup b.layer layerYs)
      r = clampN 4.0 9.0 (2.0 + sqrt (toNumber b.loc / 9.0))
      -- Pseudo-random initial jitter spread across the full SVG height
      -- so positionY has real work to do (without this, starting at
      -- targetY converges in 1 tick and the sim quits).
      seed    = toNumber ((i * 17 + 31) `mod` 100) / 100.0 - 0.5
      seedAlt = toNumber ((i * 41 + 7)  `mod` 100) / 100.0 - 0.5
    in
      { id: i
      , x: seed * (config.width * 0.6)
      , y: seedAlt * (config.height * 0.85)   -- spread across most of the column
      , vx: 0.0
      , vy: 0.0
      , fx: Nullable.null
      , fy: Nullable.null
      , moduleName: b.moduleName
      , layer: b.layer
      , targetY
      , r
      , accent: b.accent
      }

sortedLayers :: Array Bubble -> Array Int
sortedLayers bubbles =
  Array.sort (Array.fromFoldable (Set.fromFoldable (map _.layer bubbles)))

-- | Distribute layers evenly between yTop and yBottom.
computeLayerYs :: Number -> Number -> Array Int -> Map Int Number
computeLayerYs yTop yBottom layers =
  let
    n = Array.length layers
    span = yBottom - yTop
    step = if n <= 1 then 0.0 else span / toNumber (n - 1)
  in
    foldl
      (\acc { idx, layer } -> Map.insert layer (yTop + toNumber idx * step) acc)
      Map.empty
      (Array.mapWithIndex (\idx layer -> { idx, layer }) layers)

-- ----------------------------------------------------------------------------
-- Simulation

startSimulation :: Config -> Array BeeswarmNode -> Effect Unit
startSimulation _ nodes = do
  result <- runSimulation
    { engine: D3
    , setup: setup "the-prelude-beeswarm"
        [ positionY "y"  # withY (dynamic _.targetY) # withStrength (static 0.5)
        , positionX "x"  # withX (static 0.0)        # withStrength (static 0.05)
        , collide   "c"  # withRadius (dynamic \n -> n.r + 1.5) # withStrength (static 0.7)
        ]
        # withAlphaDecay 0.005
    , nodes: nodes
    , links: ([] :: Array { source :: Int, target :: Int })
    , container: "#beeswarm-nodes"
    , alphaMin: 0.0001
    }

  -- Diagnostic: layer histogram + a sample.
  let
    layerCounts = Array.foldl
      (\acc n -> Map.insertWith (+) n.layer 1 acc)
      Map.empty
      nodes
    layerEntries = Map.toUnfoldable layerCounts :: Array (Tuple Int Int)
  log ("[Beeswarm] layer histogram (" <> show (Map.size layerCounts) <> " distinct layers):")
  void $ traverse
    (\(Tuple layer count) -> log ("  layer " <> show layer <> ": " <> show count <> " modules"))
    layerEntries
  log "[Beeswarm] sample of 8 nodes (i, layer, targetY):"
  let
    sampleIdx = [0, 7, 14, 21, 28, 35, 42, 49]
    sample = Array.mapMaybe (\i -> Array.index nodes i) sampleIdx
  void $ traverse (\n -> log ("  i=" <> show n.id
                              <> " layer=" <> show n.layer
                              <> " targetY=" <> show n.targetY)) sample

  -- Initial render — circles at their starting (targetY, 0) positions.
  initial <- result.handle.getNodes
  renderNodes initial

  -- Tick subscription — update positions in place.
  tickRef <- Ref.new 0
  _ <- subscribe result.events case _ of
    Tick _ -> do
      current <- result.handle.getNodes
      tickUpdate "#beeswarm-nodes" current
      n <- Ref.read tickRef
      Ref.write (n + 1) tickRef
      -- Log positions at a few tick milestones
      when (n == 1 || n == 30 || n == 100 || n == 300) do
        log ("[Beeswarm] tick " <> show n <> " — sample positions:")
        let sampleIdx = [0, 7, 14, 21, 28, 35, 42, 49]
            sample = Array.mapMaybe (\i -> Array.index current i) sampleIdx
        void $ traverse (\node -> log ("  i=" <> show node.id
                                       <> " y=" <> show node.y
                                       <> " (target=" <> show node.targetY <> ")"
                                       <> " x=" <> show node.x)) sample
    Started   -> log "[Beeswarm] simulation started"
    Completed -> do
      n <- Ref.read tickRef
      log ("[Beeswarm] simulation settled after " <> show n <> " ticks")
    Stopped   -> pure unit

  pure unit

-- ----------------------------------------------------------------------------
-- HATS rendering

renderNodes :: Array BeeswarmNode -> Effect Unit
renderNodes nodes = do
  let tree = nodesTree nodes
  _ <- rerender "#beeswarm-nodes" tree
  pure unit

nodesTree :: Array BeeswarmNode -> Tree
nodesTree nodes =
  forEach "bubbles" Group nodes nodeKey nodeTemplate
  where
  nodeKey n = show n.id

-- | Each bubble is a Group containing a Circle. The Group carries the
-- | `data-id` and `transform="translate(x,y)"` that `tickUpdate` mutates
-- | every tick — without those two attributes tickUpdate is a no-op
-- | and bubbles never move. The Circle inside lives at (0,0).
nodeTemplate :: BeeswarmNode -> Tree
nodeTemplate n =
  elem Group
    [ thunkedStr "data-id" (show n.id)
    , thunkedStr "transform" ("translate(" <> show n.x <> "," <> show n.y <> ")")
    , staticStr "class" "bubble-group"
    ]
    [ elem Circle
        [ staticStr "cx" "0"
        , staticStr "cy" "0"
        , thunkedNum "r" n.r
        , staticStr "class" "bubble"
        , thunkedStr "id" ("bubble-" <> slugify n.moduleName)
        , thunkedStr "data-module" n.moduleName
        , thunkedStr "data-layer" (show n.layer)
        , thunkedStr "style" ("--bubble-color: " <> n.accent)
        ]
        []
    ]

-- ----------------------------------------------------------------------------
-- Helpers

-- | Make a dotted module name DOM-safe. Used both here and by the
-- | Main's article wrapper id, so the inline observer JS can pair
-- | bubble ↔ article.
slugify :: String -> String
slugify =
  String.toLower
    >>> String.replaceAll (Pattern ".") (Replacement "-")

clampN :: Number -> Number -> Number -> Number
clampN lo hi x = if x < lo then lo else if x > hi then hi else x
