# Data.Functor

## class Functor
**If you're new to PureScript, start here.** Every container that
admits a "map over its contents" operation belongs to this class —
arrays, `Maybe`, parsers, requests, futures. Once you've internalised
`Functor`, half the rest of the Prelude ([Apply](#mod-control-apply),
[Bind](#mod-control-bind), [Monad](#mod-control-monad)) is "what
happens when this same shape generalises further?"

The two laws (identity and composition) buy you something concrete:
the rewrite `map f <<< map g = map (f <<< g)` is *valid* — fusing two
passes into one isn't a happy coincidence, it's a guarantee.

## map
The `<$>` operator is just an infix alias — same function, different
syntax. Don't treat them as two things; mentally substitute `map`
whenever you see `<$>`. People reach for the operator form mid-
expression because the prefix form would force parens.

## void
The "I want the side effect, not the value" idiom. Most useful inside
`do` blocks where the trailing expression's type matters. Reading:
takes an `f a`, throws away the `a`, hands you back an `f Unit`.
