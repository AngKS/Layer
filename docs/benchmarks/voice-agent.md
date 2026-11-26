# Voice agent: commands carried out by a real model

Measured 2026-11-17. This is a first look, not a benchmark with a labelled corpus: each
command was run once.

## What was run

`VoiceAgentLiveTests` puts each command, as typed text, through the same path a call uses:
`VoiceAgent`, the dynamic profile's hosted branch, the fifteen tools, and the design's store.
Nothing was spoken, so speech recognition is not part of these numbers.

- Model: `google/gemma-4-26b-a4b`, served by LM Studio on this Mac through its
  OpenAI-compatible server, with tool calling.
- App: the Layer test host in the "Layer iPad Pro 11 (voice-mode)" simulator, iPadOS 27.2.
- Design: one iPhone screen, "Login", with a title, a "Sign in" button and an image.

To run it again:

```sh
TEST_RUNNER_LAYER_LMSTUDIO=google/gemma-4-26b-a4b xcodebuild test \
  -project Layer.xcodeproj -scheme Layer -skipPackagePluginValidation -testPlan CI \
  -destination "platform=iOS Simulator,id=<simulator>" \
  -only-testing:LayerTests/VoiceAgentLiveTests
```

`VoiceStructureLiveTests` does the same for voice's structure commands, each three times, with
`-only-testing:LayerTests/VoiceStructureLiveTests`. Its results are in
[voice-on-device.md](voice-on-device.md), "Structure wording (2026-11-26)".

LM Studio loads a model on its first request. A run that starts with the model unloaded
fails its first few commands with "Model is unloaded"; run it again.

## Results

All seven did what was asked.

| Command | What happened | Time |
|---|---|---|
| Make the sign in button green | Button restyled green | 5.7 s |
| Show me the first screen | Canvas went to "Login"; design unchanged | 1.9 s |
| Make the image half width and align it centrally | Resized to 197 pt, then centred | 6.3 s |
| Change the title's text colour to blue and make its content sound like a pirate | Text colour blue; reworded to "Ahoy, Matey!" | 7.5 s |
| Make the sign in button say Continue, then: Now make it half width | Reworded; then "it" resized to 197 pt | 1.6 s, 4.4 s |
| Make the slider wider (there is no slider) | Nothing changed; said "I don't see a slider on this screen." | 3.6 s |
| I want a profile page with user settings | New screen of 14 elements, one undo step | 37.6 s |

A new screen takes far longer than an edit because the screen itself is then written by
the screen generator, element by element.

## What it showed

- **A server can ask for several tools in one answer even when told not to.** LM Studio
  did, for the two-part commands. The session would run those at the same time and in no
  fixed order, so `HostedModelExecutor` now passes on only the first tool of an answer;
  the model asks for the next once it has the first one's result. The two-part commands
  above ran in the order spoken after that change.
- **"It" works across commands.** The second command of the pair found the button from
  the conversation and from the selection the first command left.
- **A command that fits nothing is declined in words,** with nothing changed.

## Hosted replies: numbers read, and a cap (2026-11-27)

Two changes to how a hosted model's reply to a spoken command is handled. The tools' schemas and descriptions,
`VoiceRules` and the on-device profile are as they were (3,290 tokens with one screen,
`Tools/VoiceBenchmarkHarness/run.sh baseline`). The model is sent two things it wasn't: the limit below, and, in the
turns after a call that gave a number for text, that call as it was read, its values as text and its keys in
alphabetical order.

### A number given where a tool takes text

Every voice tool's arguments are text, and the session reads a call's JSON into them. A hosted model sometimes writes a
number instead, such as `"spacing": 24`. The session can't read a number as text ("GeneratedContent does not contain
String"), so the command ended there with a general problem, before the tool ran. Before the hosted wording asked for
text, `spacing: 24` failed this way in 3 of 3 runs. The on-device model always writes text: it is held to the schema.

`HostedModelExecutor` now gathers the first tool call's arguments as they stream, and when the answer has ended it
rewrites each value given for a text argument:

| Given | Read as |
|---|---|
| A whole number: `24`, `24.0`, `1e2` | `"24"`, `"24"`, `"100"` |
| Any other number: `12.5`, `-15` | Its shortest decimal: `"12.5"`, `"-15"` |
| `true`, `false` | `"true"`, `"false"` (told apart from 1 and 0) |
| `null`, a list, an object, text | Left as written |

Which arguments are text is read from each tool's own schema, as the session hands it over, not listed per tool: a new
tool is covered as it is added. (A `GenerationSchema` writes an optional `String` as `"type": "string"` and leaves it
out of `required`.) Where a number makes sense it now does what was asked: x, y, width and height, `takeOut` `true`;
an angle or a turn; a spacing, or a layout of `2`, read as a grid of 2; a zoom level; the words of `setText` and
`addElement`; a screen's name. Where it doesn't, such as `"element": 2`, the tool gets "2" and refuses it in words, and
the model can try again, where before the command ended.

Only tool calls are read this way. Structured answers (Magic Pen's choices) are not, and the hosted rule "Give every
value a tool takes as text in quotes" stays: it was measured, and costs nothing on-device.

The model can't be made to send a number on cue under that rule, so this is covered by tests against stubbed replies
(`HostedToolCallingTests`): seven commands, from a spacing of 24 to `takeOut: true` with x 20 and y 310, each carried
out with no problem. In the live runs below no first tool call carried a number or a yes-or-no, and real tool calls
went through the gathering as before.

### A cap on a reply's length

The hosted voice profile set no limit on how long a reply could run, and the 60-second timeout only stops a stream that
goes quiet. On 2026-11-26 (round 8, 10:11:44 to 10:21:29) one reply streamed for 585 s: 27,603 tokens, at about
47 a second, only 1 of them reasoning. It was going round in the answer itself ("Wait, if the user says 'move it
down'…"), so the cap counts every token of the reply, not only its reasoning.

The number was chosen from the 1,456 hosted voice replies (system prompt "You carry out spoken design commands") in
LM Studio's own logs for 2026-11-25 and 2026-11-26, each matched to its request by its `chatcmpl` id, all
`google/gemma-4-26b-a4b`, the wording of rounds 1 to 8. Tokens are completion tokens, reasoning included.

| | Tokens |
|---|---|
| p50 / p90 / p95 / p99 (the 1,435 replies of 2026-11-26) | 186 / 734 / 1,064 / 2,027 |
| Longest ordinary reply, 2026-11-26 | 2,956 (2,945 reasoning, "Make these a row") |
| Longest ordinary reply, both days | **5,224** (4,684 reasoning, "I want a profile page with user settings", which ended in `createScreen`) |
| Replies over 4,096 / 6,144 / 8,192, the runaway aside | 1 / 0 / 0 |
| The runaway | 27,603, in 585 s |
| The answer alone (completion less reasoning), p99 | 56 |

Ordinary replies streamed at about 35 to 80 tokens a second.

- **LM Studio and OpenAI: 8,192** (`max_completion_tokens`). That is 1.57 times the longest ordinary reply, and above
  every ordinary one seen. A runaway like the one above is stopped after about 2 to 4 minutes. 4,096 would have cut off
  the profile page; 6,144 would stop a runaway a quarter sooner, with a margin of only 1.18. Cutting off an ordinary
  command is worse than a rare runaway running 2 minutes longer.
- **Anthropic: 1,024** (`max_tokens`), what voice was always sent there, now set by the profile. It is asked for no
  reasoning, and some older Claude models take no more than 4,096.
- **Only voice.** Screens and Magic Pen send what they sent before: no limit to LM Studio or OpenAI, Anthropic's
  default of 1,024.

The client now reads why a reply stopped: `finish_reason: "length"` (OpenAI, LM Studio) or `stop_reason: "max_tokens"`
(Anthropic). A reply stopped at a limit the caller set ends the command with an error, which the call shows as the
command's problem: "The model went on too long without finishing, so it was stopped. Try again, or put it another
way." What the command changed before then stays, as its one undo step, and the next command starts a conversation
afresh. A tool call cut off part way runs nothing. Before this change the session read half-written arguments as far
as they went: in a stubbed test with the executor and client as they were on main, a call cut off after
`{"element":"E2",` ran `styleElement` on E2 with no look, which was refused, and the model was asked again. A reply
stopped with no limit asked for ends as before.

**The probe.** `HostedReplyLimitLiveTests` sends LM Studio a voice command as a call does (the rules, all 25 tools,
"Make the title bigger") with a limit of 64. Run at 01:19:59 on 2026-11-27 (1-minute load 236, with other work on the
Mac), it stopped at 63 tokens, 61 of them reasoning, with `"length"`, and the client read that as a reply cut off. So
LM Studio keeps getting `max_completion_tokens`, as OpenAI does.

### The live runs

On the branch with both changes, LM Studio serving `google/gemma-4-26b-a4b` while another branch's runs shared it.
These are counts, not timings.

| Run | Started (load) | Result |
|---|---|---|
| `VoiceAgentLiveTests`, all 15 once | 01:22:17 (77) | 15 of 15 passed. The two compound commands overshot again, as on main, and are marked known issues: "make the title bigger and bold" ended at 48 pt after three restyles, and "move it down and make it half as wide" took 9 calls. No command ended with a problem. |
| `VoiceStructureLiveTests`, the eight, 3 runs each | 01:34:15 (90) | Done 23 of 24, right tool 24 of 24, as round 7. The miss was "space the row out more" raising the spacing five times (24 to 100), the repeat another change addresses. No cut-off. |

In LM Studio's log for 01:22:17 to 01:42:30, the 106 voice replies sent with the cap (matched by `chatcmpl` id; the
other branch's replies carried no limit) ran to:

| | Tokens |
|---|---|
| p50 / p90 / p95 / p99 | 139 / 666 / 1,116 / 1,431 |
| Longest | 1,544 (1,511 reasoning, "Move it down and make it half as wide") |
| Stopped with `"length"` | none |

The longest is under a fifth of the cap.

## Not measured here

- Apple Intelligence, which can't answer in the simulator. Its profile is the compact one,
  with fewer tools on an empty canvas.
- Anthropic and OpenAI. Their requests and tool calls, the limit each is sent and a reply
  cut off at it are covered by tests against stubbed responses, not by a live run.
- A real reply running to the cap. None did in these runs; LM Studio's stopping at a
  limit was probed with one of 64.
- A live tool call with a number for text. The wording asks for text, and none came.
- Speech recognition, and how misheard words affect a command.
