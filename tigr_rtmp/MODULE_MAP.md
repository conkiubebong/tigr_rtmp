# Module map

| File | Contents | Needs |
|---|---|---|
| `chunk.tg` | chunk reader and writer | tigr_flv |
| `core.tg` | handshake filler, control messages, acknowledgements, commands | tigr_flv |
| `url.tg` | rtmp / rtmps URL parsing and redaction | - |
| `publish.tg` | sans-IO publishing client | tigr_flv |
| `play.tg` | sans-IO play client | tigr_flv |
| `media.tg` | received media events | tigr_flv |
| `ingest.tg` | sans-IO server side (ingest, optional play) | tigr_flv |
| `link.tg` | non-blocking byte pipe | tigr_net |
| `net.tg` | `Publisher`, `Player`, `IngestServer`, `IngestPeer` | tigr_net |
| `rtmps.tg` | `TlsPublisher`, `TlsPlayer` | tigr_tls |
| `relay.tg` | publish + play relay server | tigr_net |

License: MIT (`LICENSE`); sources in `LICENSE-UPSTREAM`.
