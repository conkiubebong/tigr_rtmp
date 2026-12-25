# tigr_rtmp

- [Publish](#publish) - [Play](#play) - [Ingest](#ingest) - [Relay](#relay) - [rtmps](#rtmps) - [Sans-IO](#sans-io) - [Limits](#limits)

Single threaded and non-blocking. Media bodies are FLV audio/video bodies from `tigr_flv`.

## Publish

```python
from tigr_flv import avc_sequence_header, avc_frame, aac_sequence_header, AacConfig
from tigr_rtmp.net import Publisher

p: Publisher = Publisher("rtmp://127.0.0.1:1935/live/key", 1000)
while not p.ready() and not p.failed():
    p.step(10)
if p.ready():
    cfg: AacConfig = AacConfig()
    p.send_audio(0, aac_sequence_header(cfg.encode()))
    p.close()
print(p.error())          # reconnecting = make a new Publisher after your own backoff
```

`send_video` / `send_audio` / `send_metadata` return False when the session is not publishing,
or when more than `max_pending` bytes (12 MiB) are queued: drop until the next keyframe.
`send` the AVC and AAC sequence headers first and again after every reconnect.
`close()` waits (at most its timeout); `begin_close()` + `step()` does not.
`redact_rtmp_url` hides the stream key in logs; `status_code()` is the server's status code.
`fd()` / `wants_write()` let you wait in your own `Poller`.

## Play

```python
from tigr_rtmp import EV_VIDEO
from tigr_rtmp.net import Player

p: Player = Player("rtmp://127.0.0.1:1935/live/key", 1000)
while not p.done():
    for e in p.step(10):
        if e.kind == EV_VIDEO:
            print(e.timestamp_ms, len(e.data))   # FLV body, sequence header first
print(p.failed(), p.error())                     # reconnect with a new Player
```

`EV_END` and `failed() == False` mean the server said the stream is over. Many servers
(ffmpeg, MediaMTX) just close the connection instead: `failed()` with "connection closed by
the server", which is also how MediaMTX refuses a missing stream or bad credentials.
A playing stream with no bytes for `stall_timeout_ms` (6 s) fails. `session.buffer_ms` sets
the buffer length announced to the server. `rtmp://host/name` (one segment) is accepted.

## Ingest

```python
from tigr_rtmp import EV_VIDEO, EV_END
from tigr_rtmp.net import IngestServer, IngestPeer

server: IngestServer = IngestServer("0.0.0.0:1935")   # server.err is "" when listening
peer: IngestPeer = server.try_accept()                # peer.ok is False when nobody is there
if peer.ok:
    while not peer.done():
        for e in peer.step(10):
            if e.kind == EV_VIDEO:
                print(e.timestamp_ms, len(e.data))
    print("ended: " + peer.error())                   # "" after a clean unpublish
server.close()
```

Every publisher is accepted by default and **there is no authentication**. To check the key, set
`peer.session.auto_accept = False` and answer `EV_PUBLISH` (`e.app`, `e.stream`) with
`peer.session.accept()` or `peer.session.reject("why")`, then `peer.flush_output()`.

## Relay

Many publishers and players on one port; a player of `app/stream` gets what the publisher of
that path sends, with metadata, sequence headers and the current group of pictures when it joins
late. No authentication; the query of the stream name is ignored.

```python
from tigr_rtmp.relay import Relay

relay: Relay = Relay("0.0.0.0:1935")     # relay.err is "" when listening
while True:
    relay.step(10)                        # step(0) never waits
    for line in relay.take_log():
        print(line)
```

A second publisher of a busy path is refused. Players may arrive before the publisher (a
`Player` still gives up after its own `stall_timeout_ms`). A player that falls behind skips to a
later keyframe, one that stops reading is dropped. `publishers()`, `players(key)`, `close()`.
To build your own server, set `peer.session.allow_play = True`, answer `EV_PLAY` and use
`send_media` / `send_metadata` / `end_play`.

## rtmps

`tigr_rtmp.rtmps.TlsPublisher(url, config)` and `TlsPlayer(url, config)` have the `Publisher` / `Player` methods; `config` is a
`tls.ClientConfig` with server name, random `seed`, `now_ms` and optional `roots`.
tigr_tls speaks **TLS 1.3 only**. There is no rtmps ingest adapter.

## Sans-IO

`PublishSession` / `PlaySession` / `IngestSession`: `feed(received)`, send `take_output()`; see `tests/test_rtmp.tg`.
`ChunkReader` and `write_message` expose the chunk layer.

## Limits

- `IngestServer` refuses `play` unless `session.allow_play` is set; the relay has no rtmps.
- No `user:password@` (authmod) authentication; keys in the stream name or query work.
- "Simple" handshake only; no RTMPE, RTMPT, Enhanced RTMP negotiation.
- Name lookup blocks on Windows (tigr_net `resolve_start`); use an IP address to avoid it.
- Ingest messages up to 8 MiB.
