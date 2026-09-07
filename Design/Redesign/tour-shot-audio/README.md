# Tour shot audio

## Voiceover

Generated with [edge-tts](https://pypi.org/project/edge-tts) (Microsoft neural voices), not macOS `say`.
Primary voice: `en-US-AndrewMultilingualNeural`, rate −6%. `-ava` files are the
`en-US-AvaMultilingualNeural` alternates — point the `VO_*` constants in a shot's HTML at them to compare.

| File | Shot | Line |
| --- | --- | --- |
| `three-sessions.wav` | One Visible at a Time | Three sessions. One visible at a time. |
| `which-one.wav` | One Visible at a Time | Which one was waiting? For how long? |
| `scrolled-away.wav` | Scrolled Away | Last night's result? Somewhere in the scrollback. |
| `stays-where.wav` | Scrolled Away | The conclusion stays where it happened. |
| `cant-see-them.wav` | Mission to Canvas | Every window, all at once. And you still can't see them. |
| `same-work.wav` | Mission to Canvas | The same work, on one canvas. Now you can see who's waiting. |
| `agent-edits.wav` | The Strands | The agent edits. The diff answers. |
| `tests-run.wav` | The Strands | Tests run where you left them. |
| `says-so.wav` | Two Asks | When something needs you, it says so. |
| `beside-question.wav` | Two Asks | The answer was already beside the question. |
| `one-key.wav` | The Glance | One key. The whole room, at a glance. |
| `seen-without.wav` | The Glance | One done. One failed. Seen without moving. |
| `note-where.wav` | Nothing Lost | Leave a note where it happened. |
| `nothing-lost.wav` | Nothing Lost | Many threads. One surface. Nothing lost. |
| `own-ground.wav` | The turn (take) | Give every session its own ground. |
| `still-running.wav` | Collect (take) | Still running. Seen without moving. |
| `still-thinking.wav` | Close (take) | Still thinking. It'll keep. |

The last three were cut for the real take rather than a previz shot: the film
was decided as no-narration + caption tiles, then narrated after all, and its
captions say three lines the previz never needed. Same voice, same rate, same
trim-and-normalize as the rest — `Scripts/tour-audio` lays whichever of these
matches the caption being typed.

Regenerate:

```sh
python3 -m venv ttsenv && ./ttsenv/bin/pip install edge-tts
./ttsenv/bin/edge-tts --voice en-US-AndrewMultilingualNeural --rate=-6% \
  --text "..." --write-media line.mp3
afconvert -f WAVE -d LEI16@44100 -c 1 line.mp3 line.wav
```

Then trim lead/tail silence and peak-normalize to ~0.84 (edge-tts pads ~0.5s of
silence on both ends; each shot's timeline assumes trimmed clips).

## Hub story voiceover

`Scripts/tour --story hub` captions, read in Chinese by default (`tour-audio --voice -zh`,
`zh-CN-YunxiNeural` rate −4%; `-zh-xiaoxiao` is the `zh-CN-XiaoxiaoNeural` alternate).
The English readings (Andrew, `-ava` alternates) carry no suffix.

| File | Caption on screen | Chinese line |
| --- | --- | --- |
| `hub-three-agents` | Three agents on one bug. Each tile is free. | 三个 agent，同一个 bug。每一块 tile 都是自由的。 |
| `hub-pull-the-wire` | Pull the wire to a tile. Let go. It belongs. | 把线拉到 tile 上，松手，它就属于这里了。 |
| `hub-on-nothing` | Drop it on nothing. What you start is already inside. | 拉到空白处，新建的东西一开始就在里面。 |
| `hub-one-circle` | One circle. Who's in, what it's on, who's waiting. | 一个圆：谁在里面、在做什么、谁在等你。 |
| `hub-around` | Arrange them around the hub. | 让它们围着 hub 排开。 |
| `hub-give-color` | Give it a color. Everything that belongs follows. | 给它一个颜色，属于它的一切都跟着变。 |
| `hub-fold-away` | Fold it away. The sessions keep running. | 折叠起来，会话照样在跑。 |
| `hub-back-where` | One key, and it's back where it was. | 一个快捷键，它就回到原处。 |

## Music

`tour-music.js` is the shared score: a seeded corporate-style track — 112 BPM in D major
(I–V–vi–IV), soft four-on-the-floor kick, claps on 2 & 4, shaker eighths, eighth-note chord
chugs, walking bass, glockenspiel accents over a bright pad — scheduled per shot via
`TourMusic.schedule(ctx, t0, duration, { seed, ducks, finale })`. Seeds keep every replay
of a shot identical; `ducks` are `[start, length]` windows where the bed drops under the VO;
`finale: true` (Nothing Lost only) ends on a downbeat stab and rings out past the last frame.
No audio files — everything is synthesized in WebAudio at play time.
