----------------------------- MODULE Admission -----------------------------
EXTENDS FiniteSets

Workers == {"build", "exec", "loopback", "benchmark"}
VARIABLE active

Init == active = {}
Claim(w) ==
    /\ w \in Workers \ active
    /\ IF w = "benchmark" THEN active = {} ELSE "benchmark" \notin active
    /\ active' = active \cup {w}
Release(w) ==
    /\ w \in active
    /\ active' = active \ {w}
Next == \E w \in Workers : Claim(w) \/ Release(w)
Spec == Init /\ [][Next]_active

TypeOK == active \subseteq Workers
BenchmarkExclusive == "benchmark" \in active => active = {"benchmark"}
=============================================================================
