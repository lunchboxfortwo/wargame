# Wargame lobby and match protocol

## Run the server

Use Node.js (24.x). From `server/`, run `npm ci --ignore-scripts` and `npm start`. The defaults are `HOST=0.0.0.0` and `PORT=8080`. Run the ephemeral-port integration suite with `npm test`.

For a container, run `docker build -t wargame-server .` and `docker run --rm -p 8080:8080 wargame-server` from the same directory. For Fly.io, replace the app name in `fly.toml` with your existing app and deploy with `fly deploy --ha=false`. Keep one machine running. Rooms, seats, and battles live in that process's memory and are lost when it restarts. Use HTTPS and WSS behind a TLS proxy. The local server speaks HTTP and WS.

## HTTP directory

Send and read UTF-8 JSON. JSON bodies are limited to 4096 bytes. Successful responses and errors use `Cache-Control: no-store`.

| Request | Success | Body |
| --- | --- | --- |
| `GET /health` | 200 | `{"status":"ok","tickRate":10}` |
| `GET /api/lobbies` | 200 | `{"rooms": RoomSummary[]}` |
| `GET /api/lobbies?code=ABCD` | 200 | Same envelope with zero or one room. Lookup is case-insensitive. |
| `POST /api/lobbies` | 201 | `{"room": RoomSummary, "playerId": string, "playerToken": string}` |

Example create body:

```json
{"hostName":"Harbor","mapId":"archipelago_river","gameSpeed":"normal","botCount":0}
```

`hostName` is required. Use a nickname of 1 to 24 UTF-16 code units after trimming, without Unicode control or format characters. `mapId`, `gameSpeed`, and `botCount` are optional and default to the values in the example. Supported maps are `archipelago_river` (Archipelago River) and `twin_castles` (Twin Castles). `gameSpeed` is `normal` or `fast`. It changes movement and attack cadence, while the network ticks stay at 10 Hz. `botCount` is an integer from 0 to 3. Room capacity is four total seats. Keep the response token and connect as the host within 60 seconds.

`RoomSummary` has these fields:

```text
{
  roomId: string,                 // UUID
  code: string,                   // four uppercase letters from ABCDEFGHJKLMNPQRSTUVWXYZ
  hostName: string,
  mapId: "archipelago_river" | "twin_castles",
  mapName: string,
  gameSpeed: "normal" | "fast",
  playerCount: integer,
  maxPlayers: 4,
  status: "waiting" | "in_game",
  joinable: boolean
}
```

The directory includes waiting, full, and in-game rooms. `playerCount` includes bots and reserved or temporarily disconnected humans. A room is joinable when it is waiting and a seat is free.

HTTP errors use `{"error": string}`. HTTP 400 can return `invalid_url`, `invalid_code` (lookup requires four ASCII letters), `invalid_json` (includes non-object JSON), `invalid_body`, `invalid_name`, `invalid_map`, `invalid_speed`, or `invalid_bot_count`. HTTP 404 returns `not_found`, HTTP 413 returns `body_too_large`, and HTTP 503 returns `directory_full` at 128 rooms.

## Connect from Godot

Set `WebSocketPeer.inbound_buffer_size` to 1048576 before connecting. Call `WebSocketPeer.connect_to_url()` on `/ws/{roomId}` or `/ws/{code}` relative to the WS or WSS base. Unknown rooms return HTTP 404 before upgrade. HTTP 503 before upgrade means the socket limit was reached. Keep calling `poll()`, drain `get_available_packet_count()`, decode with `get_packet().get_string_from_utf8()`, and parse JSON. Send with `send_text(JSON.stringify(message))`. Server ping/pong uses WebSocket control frames handled by the peer while polling. The server sends a ping every 15 seconds and drops a socket that misses its next pong check.

Each frame carries one JSON object with a case-sensitive `type` string. Field names and enum values are case-sensitive. Send text frames of at most 16384 bytes, and allow larger incoming snapshots. The first successful message must be `C2S_JOIN` within five seconds. Rejected joins can be corrected on that socket before the deadline. Extra object fields are ignored. An example flow is to POST a lobby, connect by its room ID, send `C2S_JOIN` with the POST token, and render the ready room from the returned snapshot. A guest can connect directly by room ID or code and send `C2S_JOIN` with a locally chosen name.

## Ready room messages

`Civ` is exactly `"teutons" | "vikings" | "ottomans" | "japanese" | "random"`. `LaunchCiv` has the same values except `"random"`. Team is an integer from 1 to 4. The available colors are `"#C62828"`, `"#1565C0"`, `"#2E7D32"`, and `"#F9A825"`. A room assigns an unused color at join, with default teams 1, 2, 1, 2 in palette order. Duplicate colors are rejected. The client can use the roster from the latest room update to display available colors.

| Client message | Result |
| --- | --- |
| `{"type":"C2S_JOIN","name":"Sable"}` | Claims a free waiting seat. Naming rules match `hostName`. |
| `{"type":"C2S_JOIN","playerToken":"…"}` | Connects a reserved seat or restores an existing one. The token takes precedence if both fields are sent. |
| `{"type":"C2S_SET_PLAYER","civ":"vikings","team":1,"color":"#C62828"}` | Updates all three choices and clears the sender's ready flag. |
| `{"type":"C2S_SET_READY","ready":true}` | Sets the sender's ready flag. |
| `{"type":"C2S_ADD_BOT"}` | Host adds a ready AI seat with a random civilization if space is available. |
| `{"type":"C2S_REMOVE_BOT","playerId":"…"}` | Host removes that bot seat. |
| `{"type":"C2S_START_MATCH"}` | Host starts when every human is connected and ready. Each random civilization is resolved once. Each connected human receives a full tick-zero snapshot. |
| `{"type":"C2S_LEAVE"}` | Releases the seat immediately and closes with code 1000. During a match, the departed player's entities and accepted orders remain in play. |

Join returns a full snapshot to the joining socket before broadcasting the current lobby state. Successful ready-room edits broadcast `{"type":"S2C_LOBBY_STATE","room":Room}`. Joining by name and ready-room edits are allowed while waiting. Token joins and explicit leaves work in either room status.

```text
Room = RoomSummary plus {
  hostId: string,
  players: Player[]
}
Player = {
  id: string,
  name: string,
  civ: Civ,
  resolvedCiv: LaunchCiv | null,
  team: integer,
  color: string,
  ready: boolean,
  bot: boolean,
  connection: "reserved" | "connected" | "disconnected" | "bot" | "departed"
}
```

Player IDs are UUID strings. `resolvedCiv` is null until the match starts. `departed` occurs only in a running match. Lobby messages contain no tokens. When a host's seat expires or the host explicitly leaves, the server promotes the first connected human in roster order or the first remaining human seat. The room closes when its last human seat is released.

## Match commands and deltas

All times on the wire are integer ticks. A client starts its command sequence at 1 and increments it after each admission. Send the next exact sequence with a target tick strictly after the latest server tick and at most 20 ticks ahead. A seat's accepted target ticks must be nondecreasing. Up to eight commands per seat may target the same tick. Start with a short lead based on round-trip time, for example three ticks on a low-latency connection. A target that's too late can be resubmitted with the same sequence and a later tick after `invalid_tick`.

```json
{"type":"C2S_COMMAND","sequence":1,"tick":5,"command":{"kind":"Move","unitIds":["3"],"x":18,"z":12}}
{"type":"C2S_COMMAND","sequence":2,"tick":6,"command":{"kind":"Build","builderId":"2","building":"house","x":15,"z":15}}
{"type":"C2S_COMMAND","sequence":3,"tick":7,"command":{"kind":"Attack","unitIds":["3"],"targetId":"6"}}
```

IDs are strings from the latest synced entity state. `unitIds` must contain 1 to 16 distinct IDs. Coordinates are finite numbers in the inclusive rectangle from `(0, 0)` through `(match.width, match.height)`. Build coordinates must be integers. `building` is a key in the seat's tier of [the building catalog](buildings.json). Walls may include `"start":{"x":integer,"z":integer}` to build a connected line ending at `x,z`, with at most 48 pieces. A wall line succeeds or fails as a whole. `{"kind":"Upgrade"}` spends the current Castle Tier upgrade cost and schedules the upgrade. A command that passes wire validation receives:

```json
{"type":"S2C_COMMAND_ACK","sequence":1,"tick":5}
```

An ACK confirms admission. On the target tick the server checks ownership, placement, and target validity against current state. Commands at the same tick run in server acceptance order across all players. Every 100 ms the server sends a delta to each connected human, including when nothing changed:

```text
{
  type: "S2C_DELTA_STATE",
  tick: integer,
  commands: CommandOutcome[],
  upserts: Entity[],
  seats: { [playerId: string]: MatchSeat },
  removed: string[]
}
CommandOutcome = QueuedCommand plus {
  result: "ok" | "invalid_builder" | "invalid_placement" | "build_limit" | "build_locked"
      | "insufficient_resources" | "upgrade_unavailable" | "invalid_units" | "invalid_target"
}
QueuedCommand = { playerId: string, sequence: integer, tick: integer, command: Move | Build | Attack | Upgrade }
Move = { kind: "Move", unitIds: string[], x: number, z: number }
Build = { kind: "Build", builderId: string, building: string, x: integer, z: integer, start?: { x: integer, z: integer } }
Attack = { kind: "Attack", unitIds: string[], targetId: string }
Upgrade = { kind: "Upgrade" }
MatchSeat = { civ: LaunchCiv, stock: { Food: integer, Wood: integer, Metal: integer, Gold: integer }, tier: integer, upgradeEnd: integer }
Entity = {
  id: string,
  ownerId: string,
  kind: string,                   // keep, villager, scout, or a building catalog key
  x: number,
  z: number,
  hp: integer,
  maxHp: integer,
  facing?: [integer, integer],   // wall piece orientation along the world axes
  order: null | { kind: "Move" | "BuildSite", x: number, z: number } | { kind: "Attack", targetId: string },
  nextAttackTick: integer
}
```

Apply each delta to an entity dictionary by replacing complete records in `upserts` and deleting IDs in `removed`. Use `commands` to report outcomes and correlate predictions. Use the entity records as authoritative battlefield state. Both clients receive the same delta. The network state is independent of client simulation.

This server ships a small authoritative simulation for the lobby and network playtest. Each seat spawns with a keep, villager, and scout. Move uses straight-line movement. Build checks the owned villager, available stockpile, Castle Tier, building limits, and distance from the owned Keep and nearby entities. The client checks terrain and picks an idle or available villager. The server sends the villager to each confirmed site in order. Attack checks team and ownership, approaches the target, applies damage, and removes destroyed entities. Bots send scouts toward the nearest enemy. The online simulation has a fixed construction stockpile. Gathering and training are part of offline skirmishes.

## Full snapshot and reconnect

A successful join and a match start each send the recipient:

```text
{
  type: "S2C_FULL_SNAPSHOT",
  room: Room,
  you: {
    playerId: string,
    playerToken: string,
    nextSequence: integer,
    lastAcceptedTick: integer
  },
  match: null | {
    tick: integer,
    width: integer,
    height: integer,
    seats: { [playerId: string]: MatchSeat },
    entities: Entity[],
    pendingCommands: QueuedCommand[]
  }
}
```

The snapshot contains the entire room and current battlefield. Waiting rooms have `match: null`. A starting match begins at tick zero, with `nextSequence: 1` and `lastAcceptedTick: 0`. The first subsequent delta on that connection is exactly one tick past the snapshot. `pendingCommands` includes only the recipient's accepted commands that have yet to run, in tick and acceptance order. It can be used to reconcile local predictions. The server applies those commands without retransmission, even while the seat is disconnected.

Keep the room ID and token locally. Tokens are opaque bearer values for a seat. Send them only in the join message or receive them in the create response and your own snapshot. A lost transport retains the seat for 60 seconds from server-side disconnect detection. Open a new socket and send the same token. The new socket replaces any previous connection for that seat, which receives close code 4001. This also works before a half-open mobile socket is detected. Apply the full snapshot as a replacement for all prior room and battlefield state. Resume sequencing from `you.nextSequence` and avoid scheduling before `you.lastAcceptedTick`. If a sequence was admitted before a disconnect, resending it returns `invalid_sequence`. If a client detects a tick gap, reconnect with its token to resync. Once a seat expires or is explicitly released, the token is invalid.

## WebSocket errors

A recoverable error has shape `{"type":"S2C_ERROR","code":"…"}`. Command admission errors listed with the star also include integer `tick` and `nextSequence`.

| Area | Errors |
| --- | --- |
| Framing and routing | `text_required`, `invalid_json`, `invalid_message`, `unknown_type`, `join_required` |
| Join | `invalid_token`, `invalid_name`, `room_full`, `match_in_progress`, `room_not_found` |
| Lobby | `invalid_civ`, `invalid_team`, `invalid_color`, `color_taken`, `invalid_ready`, `host_only`, `invalid_bot`, `room_full`, `players_not_ready`, `match_in_progress` |
| Command admission | `match_not_started`, `invalid_sequence`*, `invalid_tick`*, `invalid_command`*, `tick_queue_full`* |

The server closes with code 1008 if the join deadline passes or the room expired between upgrade and join. A WebSocket message exceeding the payload limit closes with code 1009. For a lost or overloaded connection, reconnect by token while the seat is retained.
