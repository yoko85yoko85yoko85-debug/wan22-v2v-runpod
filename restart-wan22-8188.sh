#!/usr/bin/env bash
# Restart the Wan22 V2V ComfyUI on port 8188 after a Pod reboot.
# The RunPod template owns 8188 with an auth proxy + restart loop;
# kill the loop first, then the proxy, then start Wan22 V2V.
set -euo pipefail
DIR="${WAN22_DIR:-/opt/wan22-v2v}"
PORT="${WAN22_PORT:-8188}"
if [[ -f "$DIR/comfyui.pid" ]]; then kill "$(cat "$DIR/comfyui.pid")" 2>/dev/null || true; fi
pkill -f "ComfyUI/main.py" 2>/dev/null || true
LOOP_PID=$(ps -eo pid,args | grep "[b]ash /start.sh" | awk '{print $1}' | head -1 || true)
if [[ -n "$LOOP_PID" ]]; then kill "$LOOP_PID" 2>/dev/null || true; fi
PROXY_PID=$(ps -eo pid,args | grep "[a]uth_proxy.py" | awk '{print $1}' | head -1 || true)
if [[ -n "$PROXY_PID" ]]; then kill "$PROXY_PID" 2>/dev/null || true; fi
for _ in $(seq 1 15); do
  if ! (ss -ltn 2>/dev/null || netstat -ltn 2>/dev/null) | grep -q ":$PORT "; then break; fi
  sleep 1
done
WAN22_PORT="$PORT" bash "$DIR/start-comfyui.sh"
