----------------------------- MODULE Admission -----------------------------
EXTENDS FiniteSets

CONSTANTS Workers, ExclusiveWorkers
ASSUME ExclusiveWorkers \subseteq Workers
VARIABLE active

Init == active = {}
Claim(w) ==
    /\ w \in Workers \ active
    /\ IF w \in ExclusiveWorkers THEN active = {} ELSE active \cap ExclusiveWorkers = {}
    /\ active' = active \cup {w}
Release(w) ==
    /\ w \in active
    /\ active' = active \ {w}
Next == \E w \in Workers : Claim(w) \/ Release(w)
Spec == Init /\ [][Next]_active

TypeOK == active \subseteq Workers
ExclusiveAdmission == active \cap ExclusiveWorkers # {} => Cardinality(active) = 1
=============================================================================
