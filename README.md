# tigr_rtmp

RTMP publish and play clients, ingest server and live relay: sans-IO core plus a non-blocking adapter on tigr_net,
and rtmps through tigr_tls (TLS 1.3). Pure Tigr, single threaded.

Install (brings tigr_flv, tigr_net and tigr_tls):

    daomai install tigr_rtmp

API and examples: [tigr_rtmp/docs](tigr_rtmp/docs/README.md).

## Tests

    powershell -File tests\run_tests.ps1                        # unit, loopback sockets, rtmps
    powershell -File tests\interop.ps1 -Ffmpeg <ffmpeg.exe>     # publish, ingest, play, relay; add -MediaMtx <exe>
