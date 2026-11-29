# Packaging and WARP test fixtures

These files were present at the ZIP top level in the previous package. They are now kept inside the project tree so no archive entry sits outside the project folder.

- `index-check.js`: extracted JavaScript snapshot used during packaging-time syntax inspection. The source of truth remains `../../index.html`.
- `sample-config.json`: minimal sing-box config used for WARP route-generation checks.
- `warp-state.json`: example WARP routing state with sample domain suffixes.

These are test/inspection fixtures, not production configuration files. Do not copy them over `/etc/sing-box/config.json` or `/etc/sing-box/manager.json`.
