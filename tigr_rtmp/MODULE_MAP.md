# Module map

| File | Contents | Needs |
|---|---|---|
| `chunk.tg` | chunk reader and writer | tigr_flv |
| `core.tg` | handshake filler, control messages, acknowledgements, commands | tigr_flv |
| `url.tg` | rtmp / rtmps URL parsing and redaction | - |
| `publish.tg` | sans-IO publishing client | tigr_flv |
| `ingest.tg` | sans-IO ingest server | tigr_flv |
| `link.tg` | non-blocking byte pipe | tigr_net |
| `net.tg` | `Publisher`, `IngestServer`, `IngestPeer` | tigr_net |
| `rtmps.tg` | `TlsPublisher` | tigr_tls |

License: MIT (`LICENSE`); sources in `LICENSE-UPSTREAM`.
