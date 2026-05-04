# Control.Category

## class Category
Builds on [Semigroupoid](#mod-control-semigroupoid) by requiring an
*identity* arrow. With composition alone you can build chains;
identity is what makes a chain meaningful at every length, including
length zero. The empty pipeline has to compute *something* —
`identity` is the principled answer.

The identity law (`identity <<< p = p <<< identity = p`) is trivially
satisfied for the function category but genuinely rules things in or
out for less obvious instances. **See also**: Phil Freeman's
*[Counterexamples of Type Classes](https://blog.functorial.com/posts/2015-12-06-Counterexamples.html)*
on what goes wrong when an instance ships without the law holding.

## identity
The thing that does nothing, made first-class. Sounds tautological —
isn't, until you need to thread it through code that doesn't know
which category it's working in.
