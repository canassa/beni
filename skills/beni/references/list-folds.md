# Folds and maps that write elements

How the ownership checker judges a write of an element after a fold or a `List.map2`. The general
rules are in `references/lists.md`, *Ownership*.

A fold can take as its accumulator the record that holds the list it folds. The checker looks at
what the callback gives back. When the callback gives back the accumulator and not the element,
each element stays at one place, and a later write of an element is accepted:

```beni platform=browser-inline
type alias Spark =
    life : Int


type alias World =
    n : Int
    sparks : List Spark


pub step : World → World
step w =
    counted = List.foldl w.sparks w λ_ acc → { acc | n = acc.n + 1 }
    { counted | sparks = List.map counted.sparks λs → { s | life = s.life - 1 } }
```

When the callback also puts the element into the accumulator, the element is at two places, and
the write is the error `record_may_be_shared`:

```beni platform=browser-inline refused=record_may_be_shared
type alias Spark =
    life : Int


type alias World =
    n : Int
    sparks : List Spark


pub step : World → World
step w =
    counted = List.foldl w.sparks w λs acc → { acc | sparks = List.push (List.copy acc.sparks) s }
    { counted | sparks = List.map counted.sparks λs → { s | life = s.life - 1 } }
```

`List.map2` to `List.map5` give their function the element at one position of each list, as
`List.map` does. A write of an element of their answer is accepted when nothing reads the lists
after it, and no list is given twice: `List.map2 xs xs f` can hold each element at two places of
its answer.

The checker looks at each part of the answer by itself. When the accumulator is a tuple, a write
through an item of the answer that holds only the elements is accepted, also when another item
holds a record whose lists the elements share.

`Record.copy` is shallow: the copy shares the lists of the record. Here each ball's copy in `seen`
holds the ball's `trail`. After the fold, a write of each ball's `x` and of each spark is accepted:
no other value holds them.

```beni platform=browser-inline
type alias Ball =
    x : Int
    trail : List Int


type alias World =
    balls : List Ball
    sparks : List { life : Int }


cross : World, List Ball, Ball → Ball × World × List Ball
cross w seen b =
    ball = { b | x = b.x + 1 }
    ( ball, w, List.push seen (Record.copy ball) )


pub step : World → World × List Ball
step w =
    moved = List.map w.balls λb → Record.copy b
    ( balls, w2, seen ) = List.foldl moved ( [], w, [] ) λb ( acc, ww, ss ) →
        ( b2, ww2, ss2 ) = cross ww ss b
        ( List.push acc b2, ww2, ss2 )
    sparks = List.map w2.sparks λs → { s | life = s.life - 1 }
    ( { w2 | balls = List.map balls λb → { b | x = b.x * 10 }, sparks = sparks }, seen )
```

A push onto each ball's `trail` is the error `list_may_be_shared`: the copies in `seen` hold the
same lists. Copy the list too (`{ c | trail = List.copy ball.trail }` with `c = Record.copy ball`).

```beni platform=browser-inline refused=list_may_be_shared
type alias Ball =
    x : Int
    trail : List Int


type alias World =
    balls : List Ball
    sparks : List { life : Int }


cross : World, List Ball, Ball → Ball × World × List Ball
cross w seen b =
    ball = { b | x = b.x + 1 }
    ( ball, w, List.push seen (Record.copy ball) )


pub step : World → World × List Ball
step w =
    moved = List.map w.balls λb → Record.copy b
    ( balls, w2, seen ) = List.foldl moved ( [], w, [] ) λb ( acc, ww, ss ) →
        ( b2, ww2, ss2 ) = cross ww ss b
        ( List.push acc b2, ww2, ss2 )
    sparks = List.map w2.sparks λs → { s | life = s.life - 1 }
    ( { w2 | balls = List.map balls λb → { b | trail = List.push b.trail b.x }, sparks = sparks }
    , seen
    )
```

Source: `docs/design/ownership-kernel.md` §4.4, §6 rule 8 and §6 rule 10, amendments of 2026-12-28.
