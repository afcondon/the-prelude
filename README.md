# The Prelude

PureScript's [`purescript-prelude`](https://github.com/purescript/purescript-prelude) typeset as a single printed-quality book — every module rendered as a [Specimen](https://github.com/afcondon/specimen), ordered by topological sort of the import graph and prefaced by a force-directed beeswarm of the same dependency graph.

Companion to [The Elements of PureScript Style](https://github.com/afcondon/elements-of-purescript-style); they sit as peer repos under `code-typography/`.

> **Superseded — see the Specimen demo instead.**
>
> **<https://afcondon.github.io/specimen/>**
>
> Specimen's own demo site now covers everything this repository was
> built to show, and it is the one that gets maintained. This repo is
> kept for its history and for the beeswarm/topological-sort work, not
> deleted, but the demo link above is the live thing to look at.
>
> The previously advertised page — `https://afcondon.github.io/the-prelude/`,
> eventually `theprelude.purescri.pt` — is no longer the place to send
> people.

## What's in it

- All 50 modules of `purescript-prelude 6.0.2` rendered through Specimen's typesetting pipeline.
- A vertical beeswarm sidebar in the left margin: one bubble per module, packed by depth in the import graph; the active bubble is the module currently in view, click any bubble to jump.
- Per-module accent colours that cascade through marginalia and commentary.
- A right margin column carrying small "commentary chips" — clicking one expands an essay-sized panel inline in the middle column, in the module's own colour. Multiple authors per symbol get stacked chips. See *Commentary* below.

## Commentary

The right margin is **swappable**. Each commentary track is a directory under `public/commentary/`:

```
public/commentary/
  afc/
    Control.Category.md
    Data.Functor.md
    ...
```

Inside each markdown file, sections are introduced by `## <symbol-key>` headings:

- `## map` for a value
- `## class Functor` for a class
- `## instance functorMaybe` for a named instance
- `## data Proxy` for a foreign type

The body of each section is regular markdown — paragraphs, inline `code`, [links](https://example.com), `**bold**`. You can link into the book itself with anchors like `[Functor](#mod-data-functor)` (the slug is the lowercased module name with `.` → `-`).

To add a new commentary track:

1. Create `public/commentary/<your-slug>/` with one `.md` file per module you want to comment on.
2. Add an entry to `commentaryTracks` in `src/ThePrelude/Main.purs`:
   ```purescript
   commentaryTracks =
     [ { slug: "afc",     displayName: "AFC" }
     , { slug: "<yours>", displayName: "<Display Name>" }
     ]
   ```
3. Rebuild + redeploy (`spago bundle && git subtree push --prefix public origin gh-pages`).

The book makes no attempt to merge tracks into one canonical voice — every author's chip appears side-by-side in the margin, click any to read that voice. Empty modules in your track simply don't appear; you can comment on as many or as few symbols as you like.

## Build

This project depends on two **unpublished** PureScript packages, currently kept as local checkouts:

- [`afcondon/specimen`](https://github.com/afcondon/specimen) — the typesetting engine (block parser, alignment, marginalia, commentary)
- [`hylograph-libs/purescript-sigil`](https://github.com/afcondon/purescript-hylograph-libs) — the rendering primitive used by Specimen

Neither is yet on the PureScript registry — Specimen is still maturing in shape; Sigil ships as part of the Hylograph monorepo. The `spago.yaml` references both via local paths:

```yaml
extraPackages:
  sigil:
    path: /path/to/purescript-sigil
  specimen:
    path: /path/to/specimen
```

You'll need to clone both as siblings (and update those paths to wherever you've put them):

```bash
mkdir code-typography
cd code-typography

git clone https://github.com/afcondon/specimen
git clone https://github.com/afcondon/the-prelude

# Sigil is one of many libraries inside the hylograph-libs monorepo.
# Adjust the path in spago.yaml accordingly.
```

Then:

```bash
cd the-prelude
spago bundle
npx http-server public -p 3009 -c-1 --cors
open http://localhost:3009/
```

## Deploy

The site deploys via GitHub Pages from the `gh-pages` branch:

```bash
spago bundle                                    # rebuild public/bundle.js
git add public/bundle.js && git commit          # ensure bundle is in main's HEAD
git push                                        # push main
git subtree push --prefix public origin gh-pages   # publish public/ as gh-pages root
```

In repo Settings → Pages, source is **Deploy from branch**, branch `gh-pages`, folder `/` (root).

## Architecture

```
   the-prelude (this repo)
        │
        ├── ThePrelude.Main          fetches manifest, parTraverse fetches sources
        │                            and commentary, builds DAG, topo-sorts,
        │                            renders each module via Specimen
        │
        ├── ThePrelude.Topo          import graph + topo + longest-path layering
        ├── ThePrelude.Beeswarm      D3 force-sim packing of the bubble column
        │
        ├── public/examples/*.purs   prelude module sources, served as static assets
        └── public/commentary/*/    margin-note tracks (one dir per author)

   specimen (sibling repo)
        │
        └── Specimen.{Block, Markdown, Render, Sig, Preprocess, ...}
                                     reused as a library — the typesetting engine.
                                     Knows nothing about commentary semantics, just
                                     receives Map String (Array NoteCard).
```

Specimen is **library code only** — it doesn't know which book is being rendered. The Prelude is one of multiple intended consumers; the same scaffolding will host a typeset numerics group with Harry Garrood's commentary, Halogen with Honeyman et al., and so on.

## Status

**Superseded by the [Specimen demo](https://afcondon.github.io/specimen/).**
Specimen — the typesetting engine this repo was built to exercise — now
demonstrates the same capabilities directly, and does so as part of the
library that is actually maintained. There is no longer a reason to send
anyone here first.

Kept rather than deleted, because two things in it are worth preserving:
the topological sort of the import graph that determines module order, and
the force-directed beeswarm sidebar. Neither has a home in Specimen yet.

Not being actively developed. The old plan — swapping the sample commentary
for [Phil Freeman's *Counterexamples of Type Classes*](https://blog.functorial.com/posts/2015-12-06-Counterexamples.html)
as a first proper track — would now more sensibly land in Specimen.

Note the build pins exact registry versions in `extraPackages`, including
`hylograph-simulation: "0.5.0"`. That pin is deliberately not being chased
forward as the Hylograph libraries move; if this repo is ever revived,
expect to update those pins first.

## Acknowledgements

- The PureScript community for the `prelude` package itself, which is the spine of this book.
- Phil Freeman, whose *Counterexamples of Type Classes* essay was the catalyst for the swappable-tracks design.
