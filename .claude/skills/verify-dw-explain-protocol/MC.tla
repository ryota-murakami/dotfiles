---- MODULE MC ----
\* The scenario TLC checks: two new pages, a --page rewrite and a --clear,
\* all at the same time, with the explainer panel loading any listed page.
EXTENDS DwExplain, TLC
MCCalls == {"a", "b", "r", "z"}
MCKind == ("a" :> "new") @@ ("b" :> "new") @@ ("r" :> "rewrite") @@ ("z" :> "clear")
====
