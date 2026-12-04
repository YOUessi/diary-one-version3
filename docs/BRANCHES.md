# Branches

- `codex/cloud-c53-max10`: from `feature/native-v08-visual-place-gps` at `8e2be50`, clean baseline. Integrates the user-selected two-call Flash c53 strategy with maximum 10 gallery images and unchanged installed-App contract. Existing linked worktree reused. Baseline Direct tests: 39 passed.

  Deployment: source `9bf47a0`, c53 two Flash calls, model-selected gallery max10, installed App unchanged. BFF/worker use direct_vlm; worker1/algorithm1. Previous compose configuration and image retained for rollback. Branch retained separately; no merge or push.
