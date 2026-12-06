---
name: verify-voice-call
description: "Model-check how Layer's voice calls take commands and take turns (VoiceCall, VoiceCommandGate, the pencil's sends and typed changes, AppModel starting a phone call) with TLA+ and TLC: one command at a time per design, the microphone off after hang-up or let-go, nothing run after hang-up or stop, \"stop\" sparing commands given after it, no command lost in silence or left waiting on nothing, commands in the order given. Use before and after changing Layer/Voice/VoiceCall.swift, VoiceCommandGate or the VoiceRoute contract in Layer/Voice/VoiceRoute.swift, DictationRoute's start/stop, PencilVoice's listen/send/submit paths, or AppModel.startVoiceCall; or to ask whether the voice queue is still right."
---

# Verify the voice call

A design's voice commands come from two calls: the phone call, whose route listens the whole time, and the pencil's call, which starts a fresh route for each squeeze or held field and also takes changes typed into a screen's field. Both feed one `VoiceCommandGate`. All of it is `@MainActor` async code. Each run between two `await`s is one indivisible job, and the bugs live in the orders those jobs can run in. Unit tests check the orders someone wrote down. `Tools/VoiceCallModel/VoiceCall.tla` is a TLA+ model of this code, and TLC checks every order within the bounds below.

## The rules

Each rule is a promise the code makes in its doc comments. The rule names are the `INVARIANTS` in `Tools/VoiceCallModel/VoiceCall.cfg`.

| Rule | The promise | The harm if broken |
|---|---|---|
| `OneCommandAtATime` | One spoken or typed command at a time acts on a design, whichever call it came from. | Two commands close each other's undo steps and take each other's selection. |
| `TheGateIsNeverStuck` | The gate is never left taken with nobody to give it back, and nobody waits at a free gate. | Every later command waits for ever, showing "Waiting for the last command…". |
| `HangingUpTurnsTheMicrophoneOff` | Once a call has ended, none of its routes is on or still starting. | The microphone stays on after the person hung up. |
| `ALetGoListenLetsGoOfTheMicrophone` | A listen that is let go of, sent or not, stops its route. | The microphone stays on after a squeeze is over. |
| `NothingStartsAfterTheCallEnds` | No command starts after its call has ended. | The design changes after the person hung up. |
| `StopDropsTheWaitingCommands` | After "stop", the commands given before it that were waiting never run. | Commands the person cancelled still change the design. |
| `StopLeavesLaterCommandsAlone` | "Stop" drops only commands given before it: one sent after it, waiting for its words to settle, still runs. | A command given after "stop" is thrown away. |
| `NoCommandWaitsOnNothing` | A command waiting its turn always has something to wait on: a worker to take it, or a listen sent before it whose words are still settling. | The command waits for ever and never runs. |
| `CommandsRunInTheOrderGiven` | Commands start in the order they were given, spoken or typed ("that was given first, and goes first"). | "Undo that" runs before the change it was meant to undo. |
| `NoCommandIsLostInSilence` | Words given for a command are settling, waiting, under way or run, or the command gets a line saying what became of it. The exceptions are a call that ended, a closed design, or the command "stop". | The person waits for a command that never comes. |

`TypeOK` only checks that the model's variables hold the kinds of values they should.

## Known findings

A rule the code breaks goes in `KNOWN_FINDINGS` in `check.sh` and is reported to the user as a finding. Never weaken a rule, or take it out of the config, to make the check pass.

- **None.** `KNOWN_FINDINGS` in `check.sh` is empty. The last one, `CommandsRunInTheOrderGiven`, was fixed on 2026-12-06. A pencil listen was numbered when it was sent but queued when its words settled, so a later listen that settled first ran first. A typed change was numbered only once the listens it waited on had settled, after any squeeze sent meanwhile. Now the queue keeps number order, no command starts while a listen sent before it is still settling, and `PencilVoice.submit` no longer waits for listens to settle.
- **A dependency, not a bug.** `VoiceCall.start()` (the phone call) returns at `guard phase == .starting` without stopping its route. That is safe only because `DictationRoute.start` throws when it is stopped mid-start. `listen(for:)` stops the route itself in the same case. With `StopDuringStartThrows = FALSE` in a copy of the config, `HangingUpTurnsTheMicrophoneOff` breaks in four steps: start a phone call, hang up, and the route comes on anyway. A new `VoiceRoute` whose `start` can return after `stop()` must throw like `DictationRoute`, or `start()` must stop it.

## Does your change touch this?

The model covers the code below, as it stood at the sync commit. If your diff since then touches any of it, run the check, and update the model first if the change alters what the model describes.

| Code | What the model takes from it | Model actions and operators |
|---|---|---|
| `Layer/Voice/VoiceCall.swift`: `start()` | phone: route start, the `phase == .starting` guard; pencil: warm-up | `YouStartAPhoneCall`, `ThePhoneRouteStarts`, `ThePhoneRouteCannotStart`, `ThePencilCallIsReady` |
| `VoiceCall.swift`: `end()`, `end(because:)` | what hanging up stops, empties and cancels | `End` |
| `VoiceCall.swift`: `Ear`, `listen(for:)` | the open listen let go, a fresh route, the guard after `route.start` | `YouSqueezeToSpeak`, `TheListenStarts`, `TheListenCannotStart` |
| `VoiceCall.swift`: `send()` and its deadline task | numbering, `finishing`, `settling`, `finishWait`, `missedTheEnd` | `YouLetGoToSend`, `TheListenRunsOutOfTime` |
| `VoiceCall.swift`: `cancelListening()`, `stopAllListening()`, `close(_:)` | which ears close, that closing stops the route, and that closing a settling listen with commands waiting sets the worker going | `YouLetGoUnsent`, `TheDesignCloses`, `CloseEars`, `WakeTheWorker` |
| `VoiceCall.swift`: `handle(_:from:)`, `handle(_:target:number:)`, `received`, `take`, `submit`, `enqueue` | what each route event does, "stop" (dropping only what was given before it), "hang up", the queue in number order | `YouSpeak`, `TheListenSendsItsCommand`, `TheListenSendsStop`, `TheListenHeardNothing`, `TheListenFails`, `YouSayACommand`, `YouSayStop`, `YouSayHangUp`, `ThePhoneRouteFails`, `Stop`, `Enqueue`, `InOrder`, `TakeTyped` |
| `VoiceCall.swift`: `startWorker()` | the loop, the run task's `gate.enter()`, `defer { gate?.leave() }`, the `phase != .ended, !Task.isCancelled` guard, `endsCall`, no start while a listen sent before the next command is settling | `LoopHead`, `TheWorkerStarts`, `TheCommandAsksForItsTurn`, `TheCommandGetsItsTurn`, `TheCommandFinishes`, `TheWorkerHearsHowItWent` |
| `Layer/Voice/VoiceRoute.swift`: `VoiceCommandGate` (`enter`, `leave`, `giveUp`) | the line, handing the turn on, giving up when cancelled | `TheCommandAsksForItsTurn`, `TheCommandGivesUpItsTurn`, `TheCommandGetsItsTurn`, `Leave` |
| `VoiceRoute.swift`: the `VoiceRoute` protocol; `Layer/Voice/DictationRoute.swift`: `start`, `stop`, `finish`, `fail`, `tick` | how a route may answer: throws if stopped mid-start, words before a command, one answer per `finish()` | `Stopped`, `Startable`, `StopDuringStartThrows`, the `TheListen…` and `ThePhoneRoute…` events |
| `Layer/Voice/PencilVoice.swift`: `beginListening` (the `model.voice == nil` guard), `send()`, `stopHearing()`, `designClosed()`, `endIfIdle()`, `submit(_:about:)` | when the pencil listens, sends, lets go, ends; a typed change waiting for the call to start | `YouSqueezeToSpeak`, `YouLetGoToSend`, `YouLetGoUnsent`, `TheDesignCloses`, `ThePencilCallEnds`, `YouTypeAChange`, `TheTypedChangeIsDropped` |
| `Layer/App/AppModel.swift`: `startVoiceCall(route:runner:)`, `endVoiceCall()`, `windowLeftTheScreen()`, `voiceCommands` | pencils stop listening as a phone call starts; both calls share one gate; hanging up | `YouStartAPhoneCall`, `YouHangUp` |

**Sync commit: `c891416`.** On 2026-12-06 the model was confirmed to describe the code above at this commit. To see what changed since:

```sh
git diff c891416 -- Layer/Voice/VoiceCall.swift Layer/Voice/VoiceRoute.swift Layer/Voice/DictationRoute.swift Layer/Voice/PencilVoice.swift
# AppModel.swift is large: list the commits that touched the voice-call parts, then read those.
git log --oneline c891416..HEAD -G 'startVoiceCall|endVoiceCall|windowLeftTheScreen|voiceCommands|stopPencilListening' -- Layer/App/AppModel.swift
```

Also look for code that moved or is new: a covered function renamed or split, or a new caller of `VoiceCall`'s `listen`, `send`, `submit`, `end` or `stopAllListening`, or of `VoiceCommandGate`. Find those with `grep -rn` over `Layer/`.

Move the sync commit forward only once you have read every change to the covered code since it and confirmed the model describes the code at the new commit. Then rerun the check. A pass on a stale model looks like a proof and isn't one.

### What the model's variables stand for

Each action is one main-actor job: the code a task runs between two `await`s. Per call (`"phone"`, `"pen"`):

| Variable | Swift | Values |
|---|---|---|
| `gBusy`, `gWaiting` | `VoiceCommandGate.isBusy`, `waiting` | the calls whose command waits its turn, in order |
| `phase` | `VoiceCall.phase` | `"starting"`, `"listening"`, `"working"`, `"ended"` |
| `queue`, `taken`, `working` | `queue`, `commandsTaken`, `working` | command numbers; `working` is `NoNumber` when idle |
| `worker`, `workerCancelled` | the worker task | `"none"`, `"scheduled"` (made, not yet run), `"awaiting"` (`run.value`) |
| `run`, `runCancelled`, `runEndsCall` | the running task and its outcome's `endsCall` | `"none"`, `"created"`, `"waiting"` (in the gate's line), `"granted"` (`leave()` gave it the turn, not yet resumed), `"running"` (in `runner.run`), `"returned"` |
| `phoneRoute`, `said` | the phone call's route; commands it has heard | `"idle"`, `"starting"`, `"stopping"` (stopped while starting), `"on"`, `"stopped"` |
| `earRoute`, `earRole` | each `Ear`'s route; its place in `open`, `finishing`, `settling` | route as `phoneRoute` or `"unused"`; role `"unused"`, `"open"`, `"finishing"`, `"closed"` |
| `earStarted`, `earHeard`, `earNumber` | `hasStarted`, `heardWords`, `number` (given when sent) | |
| `earDeadline`, `earReplied` | its deadline task is still to fire; its route has answered | |
| `open`, `settling`, `earsMade` | `open`, `settling`; how many ears were made | `open` is 0 when none |
| `typed`, `typedTicket`, `typedNumber` | a change typed into a screen's field (`PencilVoice.submit`) | `typedNumber` is set once `VoiceCall.submit` takes it |
| `given`, `ticket`, `started`, `lines`, `dropped`, `letGo`, `endedWith` | history for the rules, not code | `ticket[c][n]` orders when each command was given; `letGo` holds commands given up by hanging up, closing, or "stop"; `endedWith[c]` is `Len(started[c])` when the call ended, or -1 |

## Run the check

```sh
Tools/VoiceCallModel/check.sh
```

- It needs `mise` (`brew install mise`). The first run installs the pinned Java (Temurin 25) and TLC (tla2tools 1.7.4, checked by SHA-256) and needs the network. After that it takes about 5 s on this Mac.
- It runs TLC on `VoiceCall.cfg`. When a rule breaks, it takes that rule out, reruns TLC on the rule alone with one worker to get the shortest path, and runs again until the rest hold. A rule that TLC can't evaluate on a state the model reaches counts as broken there. It prints each rule as `holds` or `BROKEN`, with the path for every broken rule as TLC action names, and the folder holding every TLC output.
- Exit status: `0`, every rule holds except the known findings; `1`, a rule broke that isn't a known finding; `2`, TLC couldn't run (a tool is missing, or the model doesn't parse); `3`, a known finding now holds.
- `check.sh path/to/other.cfg` runs another config, for a bigger bound or `StopDuringStartThrows = FALSE`. Keep such configs out of the repo unless they become part of the check.

## Read the result

Read every result with the pstack `/statechart` skill on `Tools/VoiceCallModel/VoiceCall.tla` and `VoiceCall.cfg`. On a failure it tells each broken rule's shortest path as plain steps. On a pass it draws how the calls move between states. If your harness won't let you invoke `/statechart` yourself, ask the user to run it. The coverage table above names the Swift each action stands for, so you can tell each step in the code's words.

## A real bug, or the model is wrong?

A new `BROKEN` is a bug candidate until you replay its path against the real code. Write a Swift Testing test that takes the path one step per action, then run it:

```sh
xcodebuild test -project Layer.xcodeproj -scheme Layer -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' -only-testing:'LayerTests/<SuiteStruct>/<testName>'
```

The fakes are in `LayerTests/VoiceCallTests.swift`: `FakeRoute`, `FakeRunner`, `eventually { }`. A pencil-level bench is in `LayerTests/PencilVoiceTests.swift`: `Bench` with `hold()`, `toggle()`, `hear(_:on:)`, `routes`, `runner` and `pencil`.

| Model action | In a test |
|---|---|
| `ThePencilCallIsReady` | `let call = VoiceCall(listening: .onRequest { let r = FakeRoute(); routes.append(r); return r }, runner: runner)`, then `await call.start()` |
| `YouSqueezeToSpeak` + `TheListenStarts` | `await call.listen(for: nil)`. To keep the route starting, set `holdsStart` on it in the `.onRequest` closure. |
| `TheListenCannotStart` | set the route's `startError` |
| `YouLetGoToSend` | `call.send()` (returns the number) |
| `YouLetGoUnsent` / `TheDesignCloses` / `ThePencilCallEnds` | `call.cancelListening()` / `call.stopAllListening()` / `call.end()` |
| `YouSpeak(e)` | `routes[e - 1].send(.hearing("…"))` |
| `TheListenSendsItsCommand(e)` / `TheListenSendsStop(e)` | `routes[e - 1].send(.command("…"))` / `.command("stop")` |
| `TheListenHeardNothing(e)` / `TheListenFails(e)` | `.nothingHeard` / `.failed("…")` |
| `TheListenRunsOutOfTime(e)` | a short `call.finishWait`, then wait |
| `YouTypeAChange` | `await bench.pencil.submit("…", about: .screenEdit(bench.screen))`, or `call.submit(_:about:)` on a call that is up |
| `TheTypedChangeIsDropped` | set `bench.routesHoldStart`, call `bench.pencil.submit` while the call starts, then end the call |
| `YouStartAPhoneCall` + `ThePhoneRouteStarts` | `let phone = VoiceCall(route: phoneRoute, runner: phoneRunner, line: PhoneLine())`, then `await phone.start()` |
| `YouSayACommand` / `YouSayStop` / `YouSayHangUp` / `ThePhoneRouteFails` | `phoneRoute.send(.command("…"))` / `.command("stop")` / `.command("hang up")` / `.failed("…")` |
| `YouHangUp` | `phone.end()` |
| sharing the gate | `let gate = VoiceCommandGate()`, then `call.gate = gate` and `phone.gate = gate` |
| `TheCommandFinishes` | `runner.holds = true` keeps a command running; `runner.holds = false` lets it finish; `runner.outcomes = [VoiceOutcome(lines: ["…"], endsCall: true)]` for a model that hangs up |
| `TheWorkerStarts`, `TheCommandAsksForItsTurn`, `TheCommandGetsItsTurn`, `TheCommandGivesUpItsTurn`, `TheWorkerHearsHowItWent` | these happen by themselves: wait with `eventually { … }`, and record starts with `call.onCommandStarts` |

- **If every step happens and the rule breaks in the test**, it is a bug. Tell the user the path as steps in the code's words and the harm in one sentence. Don't change product code unless they ask. Keep the replay test out of the commit unless they want it.
- **If a step can't happen in the code**, the model is wrong. Fix the model from the code, say what was wrong, and rerun.
- Two places lean on assumptions, and a path through them needs a second look. The first is a typed change on a starting call (see below). The second is a step that only a person could take within a few main-actor jobs of another step.

## When you change the covered code on purpose

1. Before the change, run `check.sh` and keep the result.
2. Change the model from the code, not from the result. Each run of code between two `await`s on the main actor is one action, so a new `await` splits an action in two. A new branch, a new caller of the guarded state, or a moved check changes an action. Name each action after what the person sees happen, put it in `Next`, and add it to the coverage table. Add no comments to the model: `.claude/rules/clean-code.md` forbids them.
3. Change a rule only when the promise changed on purpose, with evidence in the change: the doc comment, the tests, the commit message. Write the old wording, the new wording and the evidence in the report. Keep the bounds unless the change makes them wrong.
4. Rerun. If it passes, break your new code the way the rule guards against (drop the new guard, reorder the new step), mirror that break in a scratch copy of the model, and confirm `check.sh` catches it. Then drop the break.
5. Update the coverage table and the sync commit here, and `KNOWN_FINDINGS` in `check.sh` if a finding was fixed.

## Bounds and assumptions

- **Bounds** (`VoiceCall.cfg`): `MaxSaid = 2` commands heard by the phone route, `MaxEars = 2` pencil listens, and `MaxTyped = 1` typed change. There is one phone call and one pencil call; no new call starts after one ends. That is 885,393 distinct states. `MaxEars = 3` was also checked on 2026-12-06: 17,862,045 states in about 2 minutes, with the same results.
- **One job, one step.** All the covered code is `@MainActor`. An `await` on a call that doesn't suspend (a free gate) is not a split.
- **Routes behave as `DictationRoute` does** (`StopDuringStartThrows = TRUE`):
  - a stop during `start` makes `start` throw;
  - words are reported before a command;
  - after `finish()` the route answers once, with a command, or with `.nothingHeard` only when it heard no words, unless it fails first;
  - its stream ends only after `stop()` or a failure.
- **Route events are handled as they are sent.** The stream keeps them in order and nothing else reads it.
- **The runner always returns.** Cancelled, it may return stopped or done. Only a phone call's runner can end the call (`endsCall`).
- **A typed change on a pencil call that is still starting is taken as the call gets ready.** This is the one assumption about how long a person takes: no listen can be sent in the few jobs between `start()` returning and `PencilVoice.submit` resuming.
- **The gate's cancellation handler runs `giveUp` in a later job,** so `leave()` can hand the turn to a command already cancelled. The model covers that.

## What it doesn't cover

- A held sentence fragment (`heldFragment`, `fragmentWait`), the noise filter (`isWorthAsking`), and words other than "stop" and "hang up" that `localAction` acts on.
- Captions, levels, `commandLines` expiry, `progress(of:)`, and the pencil bubble and its modes, hold timer and silence timer.
- `PhoneLine` (a second phone call ending the first), calls started after one ends, and more than one design or window.
- When a route decides a command has ended (`UtteranceAssembler`), and what a command does to the design (`VoiceAgent`), including a cancelled command's last tool call.
- Liveness: that every command eventually finishes. Only state rules are checked. A stuck gate is caught by `TheGateIsNeverStuck`, and a command left with nothing to wait on by `NoCommandWaitsOnNothing`.
