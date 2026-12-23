# Dict and Set

`Dict k v` and `Set t` keep **insertion order, not key order**. Code that prints or encodes a
`Dict`, or folds over it, gets the entries in the order they were first inserted: a `Dict` built
from `[ ( "pear", 1 ), ( "apple", 2 ) ]` gives `pear` first. **`Dict.empty` and `Set.empty` are
functions of `⊤`**: write `Dict.empty ⊤`. A bare `Dict.empty` is a type error.

`keys`, `values`, `toList` and the folds use that
order. An insert of a key that is there already keeps its position; a remove and an insert again
put it at the end. Equality includes order: `Dict.fromList [ ( 1, "a" ), ( 2, "b" ) ]` is not
equal to `Dict.fromList [ ( 2, "b" ), ( 1, "a" ) ]`. Sort when you need key order:
`Dict.sortBy d λk _ → k`. `Dict.swap` and `Dict.insertAt` change positions; `Dict.keyAt d i` is
the key at position `i`, or `Nothing`. `Dict.empty ⊤` and `Set.empty ⊤` make new storage at each
call. `Dict.copy d` and `Set.copy s` make a shallow copy: the values stay shared.

| Operation | Cost |
|---|---|
| `Dict.get`, `Dict.member`, `Dict.size`, and the same on `Set` | expected O(1) |
| `Dict.insert`, `Dict.remove`, `Dict.update`, `Dict.swap`, `Dict.insertAt`, and the same on `Set` | O(n): each write copies the storage today, on every platform; a fold of n inserts is O(n²) |
| `Dict.sortBy`, `Set.sortBy` | O(n log n) |
| `Dict.fromList`, `map`, `filter`, `partition`, `union`, `intersect`, `diff`, and the same on `Set` | O(n), one pass |
| `toList`, `keys`, `values`, the folds | O(n) |

A fold of `Dict.insert` or `Dict.update` over n items takes O(n²): 10 000 inserts take about
2.6 s in node, and 40 000 about 55 s. To build a whole dictionary, make a list of its entries
and call `Dict.fromList` once, or use `map`, `filter` or `union`.

```beni
import Dict exposing (Dict)


pub lengths : List String → Dict String Int
lengths words = Dict.fromList (List.map words λw → ( w, String.length w ))
```

Sources: `docs/design/language.md` §6.8; `docs/design/backend.md` §4; `core/Dict.beni`; `core/Set.beni`.
