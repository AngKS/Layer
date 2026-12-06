------------------------------ MODULE VoiceCall ------------------------------
EXTENDS Integers, Sequences, FiniteSets

CONSTANTS
    MaxSaid,
    MaxEars,
    MaxTyped,
    StopDuringStartThrows

ASSUME MaxTyped \in {0, 1}

Calls == {"phone", "pen"}
Ears == 1..MaxEars
Numbers == 1..(MaxSaid + MaxEars + MaxTyped)
NoNumber == 0

Range(s) == {s[i] : i \in DOMAIN s}

VARIABLES
    gBusy,
    gWaiting,
    phase,
    queue,
    taken,
    worker,
    workerCancelled,
    run,
    runCancelled,
    runEndsCall,
    working,
    phoneRoute,
    said,
    earRoute,
    earRole,
    earStarted,
    earHeard,
    earNumber,
    earDeadline,
    earReplied,
    open,
    settling,
    earsMade,
    typed,
    typedTicket,
    typedNumber,
    given,
    ticket,
    started,
    lines,
    dropped,
    letGo,
    endedWith

gateVars == <<gBusy, gWaiting>>
callVars == <<phase, queue, taken, worker, workerCancelled, run, runCancelled, runEndsCall, working>>
notWorker == <<phase, queue, taken, workerCancelled, run, runCancelled, runEndsCall, working>>
phoneVars == <<phoneRoute, said>>
earVars == <<earRoute, earRole, earStarted, earHeard, earNumber, earDeadline, earReplied, open, settling, earsMade>>
typedVars == <<typed, typedTicket, typedNumber>>
historyVars == <<given, ticket, started, lines, dropped, letGo, endedWith>>
vars == <<gateVars, callVars, phoneVars, earVars, typedVars, historyVars>>

TypeOK ==
    /\ gBusy \in BOOLEAN
    /\ phase \in [Calls -> {"starting", "listening", "working", "ended"}]
    /\ worker \in [Calls -> {"none", "scheduled", "awaiting"}]
    /\ run \in [Calls -> {"none", "created", "waiting", "granted", "running", "returned"}]
    /\ working \in [Calls -> Numbers \cup {NoNumber}]
    /\ phoneRoute \in {"idle", "starting", "stopping", "on", "stopped"}
    /\ earRoute \in [Ears -> {"unused", "starting", "stopping", "on", "stopped"}]
    /\ earRole \in [Ears -> {"unused", "open", "finishing", "closed"}]
    /\ open \in Ears \cup {0}
    /\ settling \subseteq Numbers
    /\ typed \in {"none", "waitingForStart", "submitted", "dropped"}

Init ==
    /\ gBusy = FALSE
    /\ gWaiting = <<>>
    /\ phase = [c \in Calls |-> "starting"]
    /\ queue = [c \in Calls |-> <<>>]
    /\ taken = [c \in Calls |-> 0]
    /\ worker = [c \in Calls |-> "none"]
    /\ workerCancelled = [c \in Calls |-> FALSE]
    /\ run = [c \in Calls |-> "none"]
    /\ runCancelled = [c \in Calls |-> FALSE]
    /\ runEndsCall = [c \in Calls |-> FALSE]
    /\ working = [c \in Calls |-> NoNumber]
    /\ phoneRoute = "idle"
    /\ said = 0
    /\ earRoute = [e \in Ears |-> "unused"]
    /\ earRole = [e \in Ears |-> "unused"]
    /\ earStarted = [e \in Ears |-> FALSE]
    /\ earHeard = [e \in Ears |-> FALSE]
    /\ earNumber = [e \in Ears |-> NoNumber]
    /\ earDeadline = [e \in Ears |-> FALSE]
    /\ earReplied = [e \in Ears |-> FALSE]
    /\ open = 0
    /\ settling = {}
    /\ earsMade = 0
    /\ typed = "none"
    /\ typedTicket = 0
    /\ typedNumber = NoNumber
    /\ given = 0
    /\ ticket = [c \in Calls |-> [n \in Numbers |-> 0]]
    /\ started = [c \in Calls |-> <<>>]
    /\ lines = [c \in Calls |-> {}]
    /\ dropped = [c \in Calls |-> {}]
    /\ letGo = [c \in Calls |-> {}]
    /\ endedWith = [c \in Calls |-> -1]

-----------------------------------------------------------------------------

Stopped(r) == CASE r = "starting" -> "stopping"
                [] r = "on"       -> "stopped"
                [] OTHER          -> r

Startable == IF StopDuringStartThrows THEN {"starting"} ELSE {"starting", "stopping"}

CloseEars(S) ==
    /\ earRoute' = [e \in Ears |-> IF e \in S THEN Stopped(earRoute[e]) ELSE earRoute[e]]
    /\ earRole' = [e \in Ears |-> IF e \in S THEN "closed" ELSE earRole[e]]
    /\ earDeadline' = [e \in Ears |-> IF e \in S THEN FALSE ELSE earDeadline[e]]
    /\ open' = IF open \in S THEN 0 ELSE open
    /\ settling' = settling \ {earNumber[e] : e \in S}
closeVars == <<earRoute, earRole, earDeadline, open, settling>>

WakeTheWorker(S, q) ==
    worker' = [worker EXCEPT !["pen"] =
        IF @ = "none" /\ q # <<>> /\ \E e \in S : earNumber[e] \in settling
        THEN "scheduled" ELSE @]

UnderWay(c) ==
    Range(queue[c]) \cup ({working[c]} \ {NoNumber})
    \cup (IF c = "pen" THEN settling ELSE {})

End(c, r) ==
    /\ phase' = [phase EXCEPT ![c] = "ended"]
    /\ endedWith' = [endedWith EXCEPT ![c] = Len(started[c])]
    /\ letGo' = [letGo EXCEPT ![c] = @ \cup UnderWay(c)]
    /\ queue' = [queue EXCEPT ![c] = <<>>]
    /\ working' = [working EXCEPT ![c] = NoNumber]
    /\ runCancelled' = [runCancelled EXCEPT ![c] = TRUE]
    /\ workerCancelled' = [workerCancelled EXCEPT ![c] = TRUE]
    /\ IF c = "pen"
       THEN /\ CloseEars({e \in Ears : earRole[e] \in {"open", "finishing"}})
            /\ UNCHANGED phoneRoute
       ELSE /\ phoneRoute' = Stopped(r)
            /\ UNCHANGED closeVars
endVars == <<phase, endedWith, letGo, queue, working, runCancelled, workerCancelled, phoneRoute, closeVars>>

InOrder(q, n) ==
    LET later == {i \in DOMAIN q : q[i] > n}
        at == IF later = {} THEN Len(q) + 1 ELSE CHOOSE i \in later : \A j \in later : i <= j
    IN SubSeq(q, 1, at - 1) \o <<n>> \o SubSeq(q, at, Len(q))

Enqueue(c, n) ==
    /\ queue' = [queue EXCEPT ![c] = InOrder(@, n)]
    /\ worker' = [worker EXCEPT ![c] = IF @ = "none" THEN "scheduled" ELSE @]

AfterAll == MaxSaid + MaxEars + MaxTyped + 1

Stop(c, b) ==
    LET before == {n \in Range(queue[c]) : n < b} IN
    /\ dropped' = [dropped EXCEPT ![c] = @ \cup {<<n, b>> : n \in before}]
    /\ lines' = [lines EXCEPT ![c] = @ \cup before]
    /\ queue' = [queue EXCEPT ![c] = SelectSeq(@, LAMBDA n : n >= b)]
    /\ runCancelled' = [runCancelled EXCEPT ![c] = IF run[c] # "none" THEN TRUE ELSE @]

LoopHead(c, q, ph) ==
    IF ~workerCancelled[c] /\ ph # "ended" /\ q # <<>>
       /\ ~(c = "pen" /\ \E m \in settling : m < Head(q))
    THEN /\ queue' = [queue EXCEPT ![c] = Tail(q)]
         /\ phase' = [phase EXCEPT ![c] = "working"]
         /\ working' = [working EXCEPT ![c] = Head(q)]
         /\ run' = [run EXCEPT ![c] = "created"]
         /\ runCancelled' = [runCancelled EXCEPT ![c] = FALSE]
         /\ runEndsCall' = [runEndsCall EXCEPT ![c] = FALSE]
         /\ worker' = [worker EXCEPT ![c] = "awaiting"]
    ELSE /\ queue' = [queue EXCEPT ![c] = q]
         /\ phase' = [phase EXCEPT ![c] = IF ph = "working" THEN "listening" ELSE ph]
         /\ working' = [working EXCEPT ![c] = NoNumber]
         /\ run' = [run EXCEPT ![c] = "none"]
         /\ worker' = [worker EXCEPT ![c] = "none"]
         /\ UNCHANGED <<runCancelled, runEndsCall>>

Leave(c, st) ==
    IF gWaiting # <<>>
    THEN /\ run' = [run EXCEPT ![c] = st, ![Head(gWaiting)] = "granted"]
         /\ gWaiting' = Tail(gWaiting)
         /\ UNCHANGED gBusy
    ELSE /\ run' = [run EXCEPT ![c] = st]
         /\ gBusy' = FALSE
         /\ UNCHANGED gWaiting

TakeTyped ==
    LET n == taken["pen"] + 1 IN
    /\ taken' = [taken EXCEPT !["pen"] = n]
    /\ ticket' = [ticket EXCEPT !["pen"][n] = typedTicket]
    /\ typedNumber' = n
    /\ typed' = "submitted"
    /\ Enqueue("pen", n)

PhoneIsUp == phoneRoute # "idle" /\ phase["phone"] # "ended"

-----------------------------------------------------------------------------

YouStartAPhoneCall ==
    /\ phoneRoute = "idle"
    /\ phoneRoute' = "starting"
    /\ CloseEars(IF open # 0 THEN {open} ELSE {})
    /\ UNCHANGED <<gateVars, callVars, said, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, historyVars>>

ThePhoneRouteStarts ==
    /\ phoneRoute \in Startable
    /\ phoneRoute' = "on"
    /\ phase' = [phase EXCEPT !["phone"] = IF @ = "starting" THEN "listening" ELSE @]
    /\ UNCHANGED <<gateVars, queue, taken, worker, workerCancelled, run, runCancelled, runEndsCall, working, said, earVars, typedVars, historyVars>>

ThePhoneRouteCannotStart ==
    /\ phoneRoute \in {"starting", "stopping"}
    /\ IF phase["phone"] = "ended"
       THEN /\ phoneRoute' = "stopped"
            /\ UNCHANGED <<phase, endedWith, letGo, queue, working, runCancelled, workerCancelled, closeVars>>
       ELSE End("phone", "stopped")
    /\ UNCHANGED <<gateVars, taken, worker, run, runEndsCall, said, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, lines, dropped>>

YouSayACommand ==
    /\ phoneRoute = "on"
    /\ phase["phone"] # "ended"
    /\ said < MaxSaid
    /\ said' = said + 1
    /\ LET n == taken["phone"] + 1 IN
         /\ taken' = [taken EXCEPT !["phone"] = n]
         /\ ticket' = [ticket EXCEPT !["phone"][n] = n]
         /\ Enqueue("phone", n)
    /\ UNCHANGED <<gateVars, phase, workerCancelled, run, runCancelled, runEndsCall, working, phoneRoute, earVars, typedVars, given, started, lines, dropped, letGo, endedWith>>

YouSayStop ==
    /\ phoneRoute = "on"
    /\ phase["phone"] # "ended"
    /\ said < MaxSaid
    /\ said' = said + 1
    /\ Stop("phone", AfterAll)
    /\ UNCHANGED <<gateVars, phase, taken, worker, workerCancelled, run, runEndsCall, working, phoneRoute, earVars, typedVars, given, ticket, started, letGo, endedWith>>

YouSayHangUp ==
    /\ phoneRoute = "on"
    /\ phase["phone"] # "ended"
    /\ said < MaxSaid
    /\ said' = said + 1
    /\ End("phone", phoneRoute)
    /\ UNCHANGED <<gateVars, taken, worker, run, runEndsCall, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, lines, dropped>>

ThePhoneRouteFails ==
    /\ phoneRoute = "on"
    /\ phase["phone"] # "ended"
    /\ End("phone", "stopped")
    /\ UNCHANGED <<gateVars, taken, worker, run, runEndsCall, said, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, lines, dropped>>

YouHangUp ==
    /\ PhoneIsUp
    /\ End("phone", phoneRoute)
    /\ UNCHANGED <<gateVars, taken, worker, run, runEndsCall, said, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, lines, dropped>>

-----------------------------------------------------------------------------

ThePencilCallIsReady ==
    /\ phase["pen"] = "starting"
    /\ phase' = [phase EXCEPT !["pen"] = "listening"]
    /\ IF typed = "waitingForStart"
       THEN TakeTyped
       ELSE UNCHANGED <<taken, ticket, typedNumber, typed, queue, worker>>
    /\ UNCHANGED <<gateVars, workerCancelled, run, runCancelled, runEndsCall, working, phoneVars, earVars, typedTicket, given, started, lines, dropped, letGo, endedWith>>

YouSqueezeToSpeak ==
    /\ phase["pen"] \in {"listening", "working"}
    /\ ~PhoneIsUp
    /\ earsMade < MaxEars
    /\ LET e == earsMade + 1
           S == IF open # 0 THEN {open} ELSE {}
       IN /\ earRoute' = [x \in Ears |-> IF x = e THEN "starting"
                                         ELSE IF x \in S THEN Stopped(earRoute[x]) ELSE earRoute[x]]
          /\ earRole' = [x \in Ears |-> IF x = e THEN "open"
                                        ELSE IF x \in S THEN "closed" ELSE earRole[x]]
          /\ earDeadline' = [x \in Ears |-> IF x \in S THEN FALSE ELSE earDeadline[x]]
          /\ open' = e
          /\ settling' = settling \ {earNumber[x] : x \in S}
          /\ earsMade' = e
    /\ UNCHANGED <<gateVars, callVars, phoneVars, earStarted, earHeard, earNumber, earReplied, typedVars, historyVars>>

TheListenStarts(e) ==
    /\ earRoute[e] \in Startable
    /\ IF open = e /\ phase["pen"] # "ended"
       THEN /\ earRoute' = [earRoute EXCEPT ![e] = "on"]
            /\ earStarted' = [earStarted EXCEPT ![e] = TRUE]
       ELSE /\ earRoute' = [earRoute EXCEPT ![e] = "stopped"]
            /\ UNCHANGED earStarted
    /\ UNCHANGED <<gateVars, callVars, phoneVars, earRole, earHeard, earNumber, earDeadline, earReplied, open, settling, earsMade, typedVars, historyVars>>

TheListenCannotStart(e) ==
    /\ earRoute[e] \in {"starting", "stopping"}
    /\ earRoute' = [earRoute EXCEPT ![e] = "stopped"]
    /\ IF open = e
       THEN /\ earRole' = [earRole EXCEPT ![e] = "closed"]
            /\ open' = 0
       ELSE UNCHANGED <<earRole, open>>
    /\ UNCHANGED <<gateVars, callVars, phoneVars, earStarted, earHeard, earNumber, earDeadline, earReplied, settling, earsMade, typedVars, historyVars>>

YouLetGoToSend ==
    /\ open # 0
    /\ LET e == open
           n == taken["pen"] + 1
       IN /\ taken' = [taken EXCEPT !["pen"] = n]
          /\ earNumber' = [earNumber EXCEPT ![e] = n]
          /\ given' = given + 1
          /\ ticket' = [ticket EXCEPT !["pen"][n] = given + 1]
          /\ open' = 0
          /\ IF earStarted[e]
             THEN /\ earRole' = [earRole EXCEPT ![e] = "finishing"]
                  /\ settling' = settling \cup {n}
                  /\ earDeadline' = [earDeadline EXCEPT ![e] = TRUE]
                  /\ UNCHANGED <<earRoute, lines>>
             ELSE /\ earRoute' = [earRoute EXCEPT ![e] = Stopped(@)]
                  /\ earRole' = [earRole EXCEPT ![e] = "closed"]
                  /\ lines' = [lines EXCEPT !["pen"] = @ \cup {n}]
                  /\ UNCHANGED <<settling, earDeadline>>
    /\ UNCHANGED <<gateVars, phase, queue, worker, workerCancelled, run, runCancelled, runEndsCall, working, phoneVars, earStarted, earHeard, earReplied, earsMade, typedVars, started, dropped, letGo, endedWith>>

YouLetGoUnsent ==
    /\ open # 0
    /\ CloseEars({open})
    /\ UNCHANGED <<gateVars, callVars, phoneVars, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, historyVars>>

YouSpeak(e) ==
    /\ earRoute[e] = "on"
    /\ earRole[e] \in {"open", "finishing"}
    /\ ~earHeard[e]
    /\ earHeard' = [earHeard EXCEPT ![e] = TRUE]
    /\ UNCHANGED <<gateVars, callVars, phoneVars, earRoute, earRole, earStarted, earNumber, earDeadline, earReplied, open, settling, earsMade, typedVars, historyVars>>

TheListenSendsItsCommand(e) ==
    /\ earRoute[e] = "on"
    /\ earRole[e] = "finishing"
    /\ earHeard[e]
    /\ ~earReplied[e]
    /\ earReplied' = [earReplied EXCEPT ![e] = TRUE]
    /\ Enqueue("pen", earNumber[e])
    /\ CloseEars({e})
    /\ UNCHANGED <<gateVars, phase, taken, workerCancelled, run, runCancelled, runEndsCall, working, phoneVars, earStarted, earHeard, earNumber, earsMade, typedVars, historyVars>>

TheListenSendsStop(e) ==
    /\ earRoute[e] = "on"
    /\ earRole[e] = "finishing"
    /\ earHeard[e]
    /\ ~earReplied[e]
    /\ earReplied' = [earReplied EXCEPT ![e] = TRUE]
    /\ Stop("pen", earNumber[e])
    /\ letGo' = [letGo EXCEPT !["pen"] = @ \cup {earNumber[e]}]
    /\ CloseEars({e})
    /\ WakeTheWorker({e}, queue'["pen"])
    /\ UNCHANGED <<gateVars, phase, taken, workerCancelled, run, runEndsCall, working, phoneVars, earStarted, earHeard, earNumber, earsMade, typedVars, given, ticket, started, endedWith>>

TheListenHeardNothing(e) ==
    /\ earRoute[e] = "on"
    /\ earRole[e] = "finishing"
    /\ ~earHeard[e]
    /\ ~earReplied[e]
    /\ earReplied' = [earReplied EXCEPT ![e] = TRUE]
    /\ CloseEars({e})
    /\ WakeTheWorker({e}, queue["pen"])
    /\ UNCHANGED <<gateVars, notWorker, phoneVars, earStarted, earHeard, earNumber, earsMade, typedVars, historyVars>>

TheListenFails(e) ==
    /\ earRoute[e] = "on"
    /\ earRole[e] \in {"open", "finishing"}
    /\ CloseEars({e})
    /\ WakeTheWorker({e}, queue["pen"])
    /\ lines' = [lines EXCEPT !["pen"] = IF earNumber[e] # NoNumber THEN @ \cup {earNumber[e]} ELSE @]
    /\ UNCHANGED <<gateVars, notWorker, phoneVars, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, dropped, letGo, endedWith>>

TheListenRunsOutOfTime(e) ==
    /\ earDeadline[e]
    /\ earRole[e] = "finishing"
    /\ CloseEars({e})
    /\ WakeTheWorker({e}, queue["pen"])
    /\ lines' = [lines EXCEPT !["pen"] = IF earHeard[e] THEN @ \cup {earNumber[e]} ELSE @]
    /\ UNCHANGED <<gateVars, notWorker, phoneVars, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, dropped, letGo, endedWith>>

TheDesignCloses ==
    /\ \E e \in Ears : earRole[e] \in {"open", "finishing"}
    /\ CloseEars({e \in Ears : earRole[e] \in {"open", "finishing"}})
    /\ WakeTheWorker({e \in Ears : earRole[e] = "finishing"}, queue["pen"])
    /\ letGo' = [letGo EXCEPT !["pen"] = @ \cup {earNumber[e] : e \in {x \in Ears : earRole[x] = "finishing"}}]
    /\ UNCHANGED <<gateVars, notWorker, phoneVars, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, lines, dropped, endedWith>>

ThePencilCallEnds ==
    /\ phase["pen"] # "ended"
    /\ End("pen", phoneRoute)
    /\ UNCHANGED <<gateVars, taken, worker, run, runEndsCall, said, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, lines, dropped>>

YouTypeAChange ==
    /\ MaxTyped = 1
    /\ typed = "none"
    /\ phase["pen"] # "ended"
    /\ given' = given + 1
    /\ typedTicket' = given + 1
    /\ IF phase["pen"] = "starting"
       THEN /\ typed' = "waitingForStart"
            /\ UNCHANGED <<taken, ticket, typedNumber, queue, worker>>
       ELSE /\ ticket' = [ticket EXCEPT !["pen"][taken["pen"] + 1] = given + 1]
            /\ taken' = [taken EXCEPT !["pen"] = @ + 1]
            /\ typedNumber' = taken["pen"] + 1
            /\ typed' = "submitted"
            /\ Enqueue("pen", taken["pen"] + 1)
    /\ UNCHANGED <<gateVars, phase, workerCancelled, run, runCancelled, runEndsCall, working, phoneVars, earVars, started, lines, dropped, letGo, endedWith>>

TheTypedChangeIsDropped ==
    /\ typed = "waitingForStart"
    /\ phase["pen"] = "ended"
    /\ typed' = "dropped"
    /\ UNCHANGED <<gateVars, callVars, phoneVars, earVars, typedTicket, typedNumber, historyVars>>

-----------------------------------------------------------------------------

TheWorkerStarts(c) ==
    /\ worker[c] = "scheduled"
    /\ LoopHead(c, queue[c], phase[c])
    /\ UNCHANGED <<gateVars, taken, workerCancelled, phoneVars, earVars, typedVars, historyVars>>

TheCommandAsksForItsTurn(c) ==
    /\ run[c] = "created"
    /\ IF gBusy
       THEN IF runCancelled[c]
            THEN /\ run' = [run EXCEPT ![c] = "returned"]
                 /\ UNCHANGED <<gBusy, gWaiting, started>>
            ELSE /\ run' = [run EXCEPT ![c] = "waiting"]
                 /\ gWaiting' = Append(gWaiting, c)
                 /\ UNCHANGED <<gBusy, started>>
       ELSE IF phase[c] = "ended" \/ runCancelled[c]
            THEN /\ run' = [run EXCEPT ![c] = "returned"]
                 /\ UNCHANGED <<gBusy, gWaiting, started>>
            ELSE /\ gBusy' = TRUE
                 /\ run' = [run EXCEPT ![c] = "running"]
                 /\ started' = [started EXCEPT ![c] = Append(@, working[c])]
                 /\ UNCHANGED gWaiting
    /\ UNCHANGED <<phase, queue, taken, worker, workerCancelled, runCancelled, runEndsCall, working, phoneVars, earVars, typedVars, given, ticket, lines, dropped, letGo, endedWith>>

TheCommandGivesUpItsTurn(c) ==
    /\ run[c] = "waiting"
    /\ runCancelled[c]
    /\ run' = [run EXCEPT ![c] = "returned"]
    /\ gWaiting' = SelectSeq(gWaiting, LAMBDA x : x # c)
    /\ UNCHANGED <<gBusy, phase, queue, taken, worker, workerCancelled, runCancelled, runEndsCall, working, phoneVars, earVars, typedVars, historyVars>>

TheCommandGetsItsTurn(c) ==
    /\ run[c] = "granted"
    /\ IF phase[c] = "ended" \/ runCancelled[c]
       THEN /\ Leave(c, "returned")
            /\ UNCHANGED started
       ELSE /\ run' = [run EXCEPT ![c] = "running"]
            /\ started' = [started EXCEPT ![c] = Append(@, working[c])]
            /\ UNCHANGED <<gBusy, gWaiting>>
    /\ UNCHANGED <<phase, queue, taken, worker, workerCancelled, runCancelled, runEndsCall, working, phoneVars, earVars, typedVars, given, ticket, lines, dropped, letGo, endedWith>>

TheCommandFinishes(c) ==
    /\ run[c] = "running"
    /\ Leave(c, "returned")
    /\ \E ends \in (IF c = "phone" THEN BOOLEAN ELSE {FALSE}) :
           runEndsCall' = [runEndsCall EXCEPT ![c] = ends]
    /\ UNCHANGED <<phase, queue, taken, worker, workerCancelled, runCancelled, working, phoneVars, earVars, typedVars, historyVars>>

TheWorkerHearsHowItWent(c) ==
    /\ worker[c] = "awaiting"
    /\ run[c] = "returned"
    /\ IF phase[c] = "ended"
       THEN /\ worker' = [worker EXCEPT ![c] = "none"]
            /\ run' = [run EXCEPT ![c] = "none"]
            /\ UNCHANGED <<endVars, runEndsCall, lines>>
       ELSE /\ lines' = [lines EXCEPT ![c] = @ \cup {working[c]}]
            /\ IF runEndsCall[c] /\ c = "phone"
               THEN /\ End(c, phoneRoute)
                    /\ worker' = [worker EXCEPT ![c] = "none"]
                    /\ run' = [run EXCEPT ![c] = "none"]
                    /\ UNCHANGED runEndsCall
               ELSE /\ LoopHead(c, queue[c], phase[c])
                    /\ UNCHANGED <<endedWith, letGo, workerCancelled, phoneRoute, closeVars>>
    /\ UNCHANGED <<gateVars, taken, said, earStarted, earHeard, earNumber, earReplied, earsMade, typedVars, given, ticket, started, dropped>>

-----------------------------------------------------------------------------
Next ==
    \/ YouStartAPhoneCall
    \/ ThePhoneRouteStarts
    \/ ThePhoneRouteCannotStart
    \/ YouSayACommand
    \/ YouSayStop
    \/ YouSayHangUp
    \/ ThePhoneRouteFails
    \/ YouHangUp
    \/ ThePencilCallIsReady
    \/ YouSqueezeToSpeak
    \/ YouLetGoToSend
    \/ YouLetGoUnsent
    \/ TheDesignCloses
    \/ ThePencilCallEnds
    \/ YouTypeAChange
    \/ TheTypedChangeIsDropped
    \/ \E e \in Ears :
        \/ TheListenStarts(e)
        \/ TheListenCannotStart(e)
        \/ YouSpeak(e)
        \/ TheListenSendsItsCommand(e)
        \/ TheListenSendsStop(e)
        \/ TheListenHeardNothing(e)
        \/ TheListenFails(e)
        \/ TheListenRunsOutOfTime(e)
    \/ \E c \in Calls :
        \/ TheWorkerStarts(c)
        \/ TheCommandAsksForItsTurn(c)
        \/ TheCommandGivesUpItsTurn(c)
        \/ TheCommandGetsItsTurn(c)
        \/ TheCommandFinishes(c)
        \/ TheWorkerHearsHowItWent(c)

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------

OneCommandAtATime ==
    Cardinality({c \in Calls : run[c] = "running"}) <= 1

TheGateIsNeverStuck ==
    /\ Cardinality({c \in Calls : run[c] \in {"granted", "running"}}) <= 1
    /\ gBusy => \E c \in Calls : run[c] \in {"granted", "running"}
    /\ gWaiting # <<>> => gBusy
    /\ \A i \in DOMAIN gWaiting : run[gWaiting[i]] = "waiting"

HangingUpTurnsTheMicrophoneOff ==
    /\ phase["phone"] = "ended" => phoneRoute \notin {"starting", "on"}
    /\ phase["pen"] = "ended" => \A e \in Ears : earRoute[e] \notin {"starting", "on"}

ALetGoListenLetsGoOfTheMicrophone ==
    \A e \in Ears : earRole[e] = "closed" => earRoute[e] \notin {"starting", "on"}

NothingStartsAfterTheCallEnds ==
    \A c \in Calls : endedWith[c] >= 0 => Len(started[c]) = endedWith[c]

StopDropsTheWaitingCommands ==
    \A c \in Calls : {d[1] : d \in dropped[c]} \cap Range(started[c]) = {}

StopLeavesLaterCommandsAlone ==
    \A c \in Calls : \A d \in dropped[c] :
        d[2] = AfterAll \/ ticket[c][d[1]] < ticket[c][d[2]]

NoCommandWaitsOnNothing ==
    \A c \in Calls : (queue[c] # <<>> /\ worker[c] = "none" /\ phase[c] # "ended")
        => c = "pen" /\ \E m \in settling : m < Head(queue[c])

CommandsRunInTheOrderGiven ==
    \A c \in Calls : \A i, j \in DOMAIN started[c] :
        i < j => ticket[c][started[c][i]] < ticket[c][started[c][j]]

NoCommandIsLostInSilence ==
    \A n \in 1..taken["pen"] :
        ((\E e \in Ears : earNumber[e] = n /\ earHeard[e]) \/ n = typedNumber)
        => \/ n \in settling
           \/ n \in Range(queue["pen"])
           \/ n = working["pen"]
           \/ n \in Range(started["pen"])
           \/ n \in lines["pen"]
           \/ n \in letGo["pen"]

=============================================================================
