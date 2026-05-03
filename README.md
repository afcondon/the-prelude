# The Prelude

PureScript's [`prelude`](https://github.com/purescript/purescript-prelude) typeset as a single printed-quality book — every module rendered as a [Specimen](https://github.com/afcondon/specimen), ordered by topological sort of the import graph.

Companion to [The Elements of PureScript Style](https://github.com/afcondon/elements-of-purescript-style); they sit as peer repos under `code-typography/`.

## Status

Early prototype. Currently renders three foundational modules (`Control.Semigroupoid`, `Control.Category`, `Data.Functor`) to prove the seam with Specimen. Topological sort of the full prelude, the Minard-style topographic beeswarm prelude, and per-namespace marginalia colour-coding all pending.

## Architecture

```
   the-prelude (this repo)
        │
        ├── ThePrelude.Main          fetches manifest, parTraverse fetches sources,
        │                            renders each via Specimen, concatenates
        │
        └── public/examples/*.purs   the prelude module sources, served as static assets
                  
   specimen (path-extraPackage)
        │
        └── Specimen.{Block, Markdown, Render, Sig, Preprocess, ...}
                                     reused as a library
```

## Build

Requires a sibling clone of `specimen` at `../specimen` and `purescript-sigil` per the path in `spago.yaml`.

```bash
spago bundle
npx http-server public -p 3009 -c-1 --cors
open http://localhost:3009/
```

## What's coming

- **Topo sort** of the full 50-module prelude, derived from the import graph at build time (`Data.Graph.topologicalSort`)
- **Top index** as a text tree (shared-prefix elision) with anchors into each module
- **Marginalia accent colours** keyed by top-level namespace (`Control` / `Data` / `Record` / `Type`)
- **Minard-style topographic beeswarm** of the same dependency graph, prefacing the book
- **Cloudflare Pages** deploy
