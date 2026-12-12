# Link: Juice Tracker devices on your home network

The Mac, Windows, Apple TV and iPhone/iPad apps find each other on the home network and talk directly, with no
server in between. Link carries three things:

- **Sync:** your collection, kept the same on every device.
- **Play on TV:** a Mac or phone sends songs to the Apple TV and controls its player.
- **Party games:** phones act as buzzers for Heardle and Trivia on the TV.

Both sides (`JuiceTracker/Link.swift` for Mac, TV and iOS, and `windows/JuiceTracker.App/Link.cs`) follow this file.
Change it first.

## Finding each other

- **Bonjour service type:** `_juicetracker._tcp`, in the local domain.
- **Instance name:** the device's name as people see it ("Living Room", "Logan's MacBook").
- **TXT record:**
  - `id`: the device's id, a UUID made once and kept forever.
  - `kind`: `mac`, `windows`, `tv` or `phone`.
  - `v`: the protocol version, `1`.
- **Who connects:** every app listens on any free TCP port and browses for others. When two devices see each other,
  only the one whose `id` sorts lower (ordinal, byte by byte) opens the connection, so there is one connection per
  pair. The other side waits for it.
- **Ignored peers:** a device ignores its own `id`, and any peer advertising a different `v`.

## Messages

- **Format:** UTF-8 JSON objects, one per line (each ends with `\n`, and a message has no raw newlines inside it).
  Every message has a `"type"`.
- **Unknown messages:** an unknown `type` is ignored, so newer apps can add messages.
- **Too long:** a line over 8 MB closes the connection.

### hello (both sides, first thing on a new connection)

```json
{"type": "hello", "id": "6F1C…", "kind": "mac", "name": "Logan's MacBook", "v": 1}
```

After both hellos, each side sends one `sync` with its whole document.

### sync (both sides)

```json
{"type": "sync", "entries": { "<key>": {"t": 1765000000000, "d": "6F1C…", "v": <value>}, … }}
```

- **When it's sent:** once after hello, then again (to every peer) 2 seconds after the last local change.
- **On receipt:** merge the entries, apply the changed keys to the app's own data, and send no reply. Because both
  sides sent everything on connect, they end up the same.

An entry is one thing that can change on its own:

| field | meaning |
|-------|---------|
| `t`   | when it last changed, in milliseconds since 1970 (UTC) |
| `d`   | the `id` of the device that changed it |
| `v`   | its value (left out when removed) |
| `del` | `true` when it was removed |

**Merge rule** (`Engine.syncMerge`, and its C# copy): for each key, keep whichever entry is newer.
- The larger `t` wins.
- If `t` is equal, the larger `d` (ordinal) wins.
- If `t` and `d` are both equal, keep the local entry.

A removal is just a newer entry with `del`, so removals spread like any other change. `tests/fixtures/sync.json` holds
cases both engines must pass.

**Keys:**

| key | value | Mac / Windows source | TV / iPhone |
|-----|-------|----------------------|-------------|
| `wish/<song id>` | the date it was added, ISO 8601 | wishlist | wishlist |
| `wishOrder` | `[song id]`, the wishlist ranked | wish order | — (kept, passed on) |
| `note/<song id>` | the note's text | notes | notes |
| `rating/<song id>` | 1–5 | ratings | ratings |
| `tierList/<list id>` | `{"id", "name", "era", "rows": [[song id] × 5]}` (S to D) | tier lists | tier lists |
| `game/heardleSaved`, `game/heardleStats`, `game/heardleCounted` | the strings the games keep today | Heardle | Heardle |
| `game/wordleSaved`, `game/wordleStats`, `game/wordleCounted` | the same, for Wordle | Wordle | Wordle |
| `trivia/<key>` | a best score (number) | trivia bests | trivia bests |

- **Unknown keys:** a device keeps keys it doesn't use and passes them on.
- **Removals are kept:** removed entries stay in the document so the removal reaches devices that were off.
  `shortcut:` the document only grows. That's fine for one person's collection; prune removals older than a year if
  it ever matters.

### play (Mac or phone → TV)

```json
{"type": "play", "songs": ["<song id>", …], "index": 0, "position": 12.5}
```

The TV plays the songs it has in Plex, starting at `songs[index]` (or the next one it has), from `position` seconds,
and shows its Player.

### control (Mac or phone → TV)

```json
{"type": "control", "action": "toggle"}             // play, pause, toggle, next, previous
{"type": "control", "action": "seek", "position": 90}
```

### nowPlaying (TV → everyone connected)

```json
{"type": "nowPlaying", "song": "<song id>" | null, "playing": true, "time": 61.2, "length": 214}
```

Sent when the song or play state changes, after a seek, and every 5 seconds while playing.

### Party games (TV hosts, phones play)

| type | direction | body |
|------|-----------|------|
| `party.open` | TV → all | `{"game": "heardle" \| "trivia"}`: a game is open to join |
| `party.join` | phone → TV | `{"name": "Logan"}` |
| `party.players` | TV → phones | `{"players": [{"id", "name", "score"}]}` |
| `party.question` | TV → phones | `{"round": 3, "prompt": "…", "choices": ["…", …]}` |
| `party.buzz` | phone → TV | `{"round": 3, "choice": 1, "ms": 2140}` (ms since the question showed) |
| `party.result` | TV → phones | `{"round": 3, "correct": 1, "first": "<player id>" \| null, "players": [ … ]}` |
| `party.close` | TV → phones | `{}` |

- **Scoring:** the TV scores each round. The fastest right answer gets 3 points and every other right answer gets 1.
- **Late buzzes:** a buzz after the result has gone out is ignored.
