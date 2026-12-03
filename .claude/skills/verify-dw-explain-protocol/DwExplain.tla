---------------------------- MODULE DwExplain ----------------------------
(***************************************************************************)
(* A model of how `dw explain` publishes an explainer page while other     *)
(* `dw explain` calls and the HUD's explainer panel run at the same time.  *)
(*                                                                         *)
(* Code it describes (skills/desktop-walkthrough):                         *)
(*   scripts/dw  cmd_explain      the page path (hold_lock .dw-lock 7,     *)
(*                                numbering, explain_build, record_page,   *)
(*                                release, the wait for rendered.json) and *)
(*                                the --clear path                         *)
(*   scripts/dw  explain_build    index.json rewritten through jq and mv:  *)
(*                                pages gains N, .current is set           *)
(*   scripts/dw  record_page      the record's pages/ (lock 8, nested      *)
(*               record_clear     inside lock 7 on every explain path)     *)
(*   scripts/dw  hold_lock        flock on a descriptor: one holder        *)
(*   explainer/page.html          a loaded page posts                      *)
(*                                {type:'rendered', page: data.n}          *)
(*   hud/Explainer.swift          case "rendered": writes rendered.json    *)
(*                                (the page number, overwriting the last)  *)
(*                                                                         *)
(* One step of this model is one step the code takes without another       *)
(* process seeing a half-done state: each index.json and rendered.json     *)
(* write is a rename or a single small write, and everything between       *)
(* hold_lock 7 and release_lock 7 is one critical section, but the panel   *)
(* still runs between its steps.                                           *)
(*                                                                         *)
(* Left out, on purpose: explain_code_held and the code cache (lock 9):    *)
(* explain_code_clear's own comment says a read that ends after a clear    *)
(* may put its entry back, and that this is harmless; file-system failures *)
(* (a failing record_page leaves the page in the panel but not in the      *)
(* record and prints a retry, so RecordMatchesPanel is claimed only for    *)
(* runs where no file operation fails); the page's diagram errors (a       *)
(* confirmed page is exit 0 or 1). SKILL.md, Scope, has the full list.     *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
    Calls,      \* the dw explain calls that run at the same time
    Kind,       \* Kind[c] \in {"new", "rewrite", "clear"}: dw explain <md>,
                \*   dw explain <md> --page N, dw explain --clear
    NoCall,     \* a model value: nobody holds the lock
    Variant     \* "code": the code as it is; "unlock-early": a broken copy
                \*   that lets go of lock 7 right after taking the number

VARIABLES
    lock7,      \* the call that holds $EXPLAIN/.dw-lock (fd 7), or NoCall
    pages,      \* the page numbers $EXPLAIN/index.json lists (.pages[].n)
    current,    \* .current of index.json: the page the panel shows
    record,     \* the page numbers in the record's pages/ folder
    rendered,   \* <<.page of $EXPLAIN/rendered.json, the build it came from>>;
                \*   <<0, 0>> while the file is absent
    builds,     \* how many pages have been built: each build's id
    pageBuild,  \* pageBuild[p]: the id of the build page p was last written by
    loaded,     \* <<page, build>> the panel has loaded and not reported yet,
                \*   or <<0, 0>>
    reported,   \* every <<page, build>> the panel has reported (history)
    pc,         \* each call's next step
    num,        \* the page number each call took
    shown,      \* the .current each call read when it took its number
    myBuild,    \* the build id of each call's page
    exitCode,   \* each call's exit status once it is done; -1 before
    lostAck,    \* the calls that said "did not confirm it rendered" although
                \*   the panel had already reported their page by then
    staleAck    \* the calls that took a report of an earlier version of
                \*   their page as the confirmation of theirs

vars == <<lock7, pages, current, record, rendered, builds, pageBuild,
          loaded, reported, pc, num, shown, myBuild, exitCode, lostAck, staleAck>>

MaxPages == Cardinality(Calls)
PageIds  == 1..MaxPages
Max(S)   == IF S = {} THEN 0 ELSE CHOOSE x \in S : \A y \in S : y <= x

TypeOK ==
    /\ lock7 \in Calls \cup {NoCall}
    /\ pages \subseteq PageIds /\ record \subseteq PageIds
    /\ current \in 0..MaxPages
    /\ rendered \in {<<0, 0>>} \cup (PageIds \X (1..MaxPages))
    /\ builds \in 0..MaxPages
    /\ pageBuild \in [PageIds -> 0..MaxPages]
    /\ exitCode \in [Calls -> {-1, 0, 1, 3}]

Init ==
    /\ lock7 = NoCall
    /\ pages = {} /\ current = 0 /\ record = {}
    /\ rendered = <<0, 0>>
    /\ builds = 0 /\ pageBuild = [p \in PageIds |-> 0]
    /\ loaded = <<0, 0>> /\ reported = {}
    /\ pc = [c \in Calls |-> "lock"]
    /\ num = [c \in Calls |-> 0] /\ shown = [c \in Calls |-> 0]
    /\ myBuild = [c \in Calls |-> 0]
    /\ exitCode = [c \in Calls |-> -1]
    /\ lostAck = {} /\ staleAck = {}

Goto(c, step) == pc' = [pc EXCEPT ![c] = step]
Finish(c, code) == /\ pc' = [pc EXCEPT ![c] = "done"]
                   /\ exitCode' = [exitCode EXCEPT ![c] = code]

(* hold_lock "$EXPLAIN/.dw-lock" 7 (cmd_explain, both paths) *)
TakeLock(c) ==
    /\ pc[c] = "lock" /\ lock7 = NoCall
    /\ lock7' = c
    /\ Goto(c, IF Kind[c] = "clear" THEN "clearRecord" ELSE "number")
    /\ UNCHANGED <<lostAck, staleAck, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* hold_lock gives up after DW_LOCK_WAIT: "being changed by another dw:
   nothing changed", exit 1 *)
LockBusy(c) ==
    /\ pc[c] = "lock" /\ lock7 # NoCall
    /\ Finish(c, 1)
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild>>

(* n=$(jq .current); n = max(pages)+1 unless --replace; --page N takes N,
   and "there is no page N" dies (the lock ends with the process) *)
Number(c) ==
    /\ pc[c] = "number"
    /\ shown' = [shown EXCEPT ![c] = current]
    /\ IF Kind[c] = "new"
         THEN /\ num' = [num EXCEPT ![c] = Max(pages) + 1]
              /\ Goto(c, IF Variant = "unlock-early" THEN "unlockEarly" ELSE "rmRendered")
              /\ UNCHANGED <<lostAck, staleAck, lock7, exitCode>>
         ELSE IF pages = {}
           THEN /\ Finish(c, 1) /\ lock7' = NoCall /\ UNCHANGED num
           ELSE /\ \E p \in pages : num' = [num EXCEPT ![c] = p]
                /\ Goto(c, IF Variant = "unlock-early" THEN "unlockEarly" ELSE "rmRendered")
                /\ UNCHANGED <<lostAck, staleAck, lock7, exitCode>>
    /\ UNCHANGED <<lostAck, staleAck, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, myBuild>>

(* The broken copy: release_lock 7 right after the number is taken *)
UnlockEarly(c) ==
    /\ pc[c] = "unlockEarly"
    /\ lock7' = NoCall
    /\ Goto(c, "rmRendered")
    /\ UNCHANGED <<lostAck, staleAck, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* rm -f "$EXPLAIN/rendered.json", before explain_build *)
RmRendered(c) ==
    /\ pc[c] = "rmRendered"
    /\ rendered' = <<0, 0>>
    /\ Goto(c, "build")
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, record, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* explain_build: the page's HTML, then index.json through jq and mv:
   pages gains N and .current becomes N, or the shown page for --page *)
Build(c) ==
    /\ pc[c] = "build"
    /\ builds' = builds + 1
    /\ pageBuild' = [pageBuild EXCEPT ![num[c]] = builds + 1]
    /\ myBuild' = [myBuild EXCEPT ![c] = builds + 1]
    /\ pages' = pages \cup {num[c]}
    /\ current' = IF Kind[c] = "rewrite" /\ shown[c] # 0 THEN shown[c] ELSE num[c]
    /\ Goto(c, "record")
    /\ UNCHANGED <<lostAck, staleAck, lock7, record, rendered, loaded, reported, num, shown, exitCode>>

(* record_page "$n" ... (lock 8 inside lock 7) *)
Record(c) ==
    /\ pc[c] = "record"
    /\ record' = record \cup {num[c]}
    /\ Goto(c, IF Variant = "unlock-early" THEN "code" ELSE "unlock")
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* release_lock 7 *)
Unlock(c) ==
    /\ pc[c] = "unlock"
    /\ lock7' = NoCall
    /\ Goto(c, "code")
    /\ UNCHANGED <<lostAck, staleAck, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* explain_code_held (time passes); a --page rewrite of a page the reader
   is not on returns 0 here: "the reader sees it when paging back" *)
CodeRead(c) ==
    /\ pc[c] = "code"
    /\ IF Kind[c] = "rewrite" /\ num[c] # shown[c]
         THEN Finish(c, 0)
         ELSE /\ Goto(c, "wait") /\ UNCHANGED exitCode
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild>>

(* The loop of 20 x 0.5 s: .page of rendered.json equals N *)
Confirmed(c) ==
    /\ pc[c] = "wait" /\ rendered[1] = num[c]
    /\ Finish(c, 0)
    /\ staleAck' = IF rendered[2] # myBuild[c] THEN staleAck \cup {c} ELSE staleAck
    /\ UNCHANGED <<lostAck, lock7, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild>>

(* After the loop it still is not: "page N written, but the panel did not
   confirm it rendered (HUD closed?)", exit 3. Ten seconds can run out at
   any moment relative to the other processes, so it may happen whenever
   rendered.json does not name N *)
TimedOut(c) ==
    /\ pc[c] = "wait" /\ rendered[1] # num[c]
    /\ Finish(c, 3)
    /\ lostAck' = IF <<num[c], myBuild[c]>> \in reported THEN lostAck \cup {c} ELSE lostAck
    /\ UNCHANGED <<staleAck, lock7, pages, current, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild>>

(* --clear: record_clear (lock 8) *)
ClearRecord(c) ==
    /\ pc[c] = "clearRecord"
    /\ record' = {}
    /\ Goto(c, "clearIndex")
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* --clear: pages moved aside, the staged empty index renamed into place *)
ClearIndex(c) ==
    /\ pc[c] = "clearIndex"
    /\ pages' = {} /\ current' = 0
    /\ Goto(c, "clearRendered")
    /\ UNCHANGED <<lostAck, staleAck, lock7, record, rendered, builds, pageBuild,
                   loaded, reported, num, shown, myBuild, exitCode>>

(* --clear: rm -f rendered.json, explain_code_clear, release_lock 7 *)
ClearRendered(c) ==
    /\ pc[c] = "clearRendered"
    /\ rendered' = <<0, 0>>
    /\ lock7' = NoCall
    /\ Finish(c, 0)
    /\ UNCHANGED <<lostAck, staleAck, pages, current, record, builds, pageBuild,
                   loaded, reported, num, shown, myBuild>>

(* The panel loads a listed page: the one index.json names as current after
   a change, or any other the reader pages to *)
PanelLoads ==
    /\ \E p \in pages : loaded' = <<p, pageBuild[p]>>
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, record, rendered, builds, pageBuild,
                   reported, pc, num, shown, myBuild, exitCode>>

(* The loaded page posts {type:'rendered', page: data.n}; Explainer.swift
   writes rendered.json, over the one before *)
PanelReports ==
    /\ loaded # <<0, 0>>
    /\ rendered' = loaded
    /\ reported' = reported \cup {loaded}
    /\ loaded' = <<0, 0>>
    /\ UNCHANGED <<lostAck, staleAck, lock7, pages, current, record, builds, pageBuild,
                   pc, num, shown, myBuild, exitCode>>

Next ==
    \/ \E c \in Calls :
         \/ TakeLock(c) \/ LockBusy(c) \/ Number(c) \/ UnlockEarly(c)
         \/ RmRendered(c) \/ Build(c) \/ Record(c) \/ Unlock(c)
         \/ CodeRead(c) \/ Confirmed(c) \/ TimedOut(c)
         \/ ClearRecord(c) \/ ClearIndex(c) \/ ClearRendered(c)
    \/ PanelLoads \/ PanelReports

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
(* The properties, each in one sentence *)

(* A new page never takes a number the panel already lists, so it never
   overwrites another page in the panel or the record. *)
NoNumberCollision ==
    \A c \in Calls : (pc[c] = "build" /\ Kind[c] = "new") => num[c] \notin pages

(* Whenever no dw explain is between hold_lock 7 and release_lock 7, the
   record holds exactly the pages the panel lists. *)
RecordMatchesPanel ==
    (lock7 = NoCall /\ \A c \in Calls : pc[c] \notin {"unlockEarly", "rmRendered", "build", "record"})
        => record = pages

(* dw explain says "the panel did not confirm it rendered" (exit 3) only
   when, by then, the panel has not reported this call's page. A panel that
   reports later than the wait is not a lost confirmation. *)
AckSound == lostAck = {}

(* When dw explain takes the panel's report as its page's confirmation (and
   prints that report's diagram errors), the report is of the version this
   call built, not of an earlier version of the same page number. *)
AckFresh == staleAck = {}
=============================================================================
