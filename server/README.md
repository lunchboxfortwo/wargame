# Lobby server

Run `npm ci --ignore-scripts` and `npm start` on Node.js 24. Run `npm test` for the lobby and reconnect integration checks. See [the protocol](PROTOCOL.md) for HTTP and WebSocket messages.

## Brood War on a private server

Activate Emscripten (4.0.23) and run `bash tools/build_openbw_wasm.sh` from the checkout. The build fetches the pinned open1161HD revision and writes the engine to `server/broodwar/wasm/`. This fork supplies the interpreter for the original melee AI scripts in the MPQs. The upstream OpenBW core has no published redistribution license, so the generated engine is built locally. [OpenBW license discussion](https://github.com/OpenBW/openbw/issues/17)

The server finds `bw-mpq` or `sc-mpq` in its user's home. Set `BW_MPQ_DIR` if the archives live elsewhere. Put your classic installation archives (`StarDat.mpq`, `BrooDat.mpq`, and optionally `patch_rt.mpq`) in that directory and put your melee maps there or in its `maps/` subdirectory. On a shared network, bind the server to your private LAN or Tailscale address with `HOST`. The MPQ endpoints use the same listener as lobbies and can be reached by any client that can reach that listener.

In Wargame Settings, save the private server URL and tap **Brood War**. You can also open `/broodwar/` directly in your mobile browser. The game caches the files per server URL after the first sync. If the server has no game files, choose them in the browser instead. In a match, drag to pan and tap the minimap to jump. To construct a building, choose it in the command card, tap a site, then tap **Place here**.

Run the live Chromium test after building the engine. The test uses the host's ICCup Python map. A plain `npm test` skips the live test when the local engine or game directory is missing. Setting `BW_MPQ_DIR` requires a local engine build. Point `BW_CHROMIUM` at a Chromium executable if Chrome is elsewhere. Set `BW_SCREENSHOT` to save the rendered match.

```sh
BW_MPQ_DIR=/path/to/bw-mpq npm test
```
