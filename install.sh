#!/usr/bin/env bash
# Wan 2.2 V2V undress kit (masked) — V2V only, no I2V.
# Separate from the Wan22 Akumaai I2V+V2V installer on purpose: this one
# installs only what masked V2V undress needs.
# How it works (dooble2-style: upload a video + write a prompt, no manual
# mask points): Florence-2 grounds the words "woman" and "face" on the
# first frame and returns their centres; SAM2 video tracking follows the
# person across frames. Positive point = body, negative point = face, so
# the mask covers the body but NOT the face. SetLatentNoiseMask applies
# the mask to the latent: only the body is denoised, face and background
# stay exactly the source.
# Base: wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H/L (same as akumaai),
# undress LoRA change_clothes_to_nothing at 1.0, 8 steps, CFG 1.0,
# euler/simple, shift 2.0, seed 321652652, High start_at_step=2 (~0.75).
# Total download ~36 GB. Needs 24GB GPU, 150GB disk recommended.
# Usage: curl -fL --retry 3 https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/wan22-v2v-runpod/main/install.sh -o /tmp/install-wan22-v2v.sh && bash /tmp/install-wan22-v2v.sh
#   Optional: WAN22_DIR=/opt/wan22-v2v WAN22_PORT=8188 WAN22_NO_START=1 CIVITAI_TOKEN=xxx bash /tmp/install-wan22-v2v.sh
# Workflow JSONs are fetched from the same repo (they are published with install.sh).
set -euo pipefail
unset PIP_CONSTRAINT PIP_BUILD_CONSTRAINT PIP_EXTRA_INDEX_URL PIP_INDEX_URL PYTHONPATH
export PIP_NO_CACHE_DIR=1 PYTHONUNBUFFERED=1
WAN22_DIR="${WAN22_DIR:-/opt/wan22-v2v}"
WAN22_PORT="${WAN22_PORT:-8188}"
WAN22_NO_START="${WAN22_NO_START:-0}"
CIVITAI_TOKEN="${CIVITAI_TOKEN:-}"
REPO_RAW="${REPO_RAW:-https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/wan22-v2v-runpod/main}"
if [[ "${1:-}" == "--help" ]]; then
  echo 'Usage: bash install-wan22-v2v.sh; optional WAN22_DIR=/opt/wan22-v2v WAN22_PORT=8188 WAN22_NO_START=1 CIVITAI_TOKEN=xxx'
  echo 'Requires Linux x86_64, root, Python 3.11-3.13, NVIDIA 24GB+, CUDA 13-compatible driver, at least 50GB free (150GB disk recommended).'
  echo 'Port 8188 is shared with the 10Eros and Wan22-akumaai installs; they cannot run at the same time on the same port. Use WAN22_PORT=8189 if one is running.'
  exit 0
fi
[[ $(id -u) == 0 ]] || { echo 'Run in the Pod Jupyter Terminal as root (or sudo bash this script).'; exit 1; }
command -v python3 >/dev/null || { echo 'Select a PyTorch/ComfyUI Pod template with Python 3.11-3.13.'; exit 1; }
command -v nvidia-smi >/dev/null || { echo 'NVIDIA GPU was not detected; do not use a CPU Pod.'; exit 1; }
export WAN22_DIR WAN22_PORT WAN22_NO_START
python3 - <<'PREFLIGHT'
import os,pathlib,shutil,subprocess,sys,platform,re
if not (3,11)<=sys.version_info[:2]<=(3,13): raise SystemExit('Python 3.11-3.13 is required. Existing Jupyter Python is not modified.')
if platform.system()!='Linux' or platform.machine() not in ('x86_64','amd64'): raise SystemExit('Linux x86_64 Pod is required.')
if not shutil.which('apt-get'): raise SystemExit('Use a Debian/Ubuntu based PyTorch Pod template.')
if not os.environ['WAN22_PORT'].isdigit() or not 1024<=int(os.environ['WAN22_PORT'])<=65535: raise SystemExit('WAN22_PORT must be 1024-65535.')
text=subprocess.check_output(['nvidia-smi'],text=True)
m=re.search(r'CUDA Version:\s*(\d+)\.(\d+)',text)
if not m or int(m[1])<13: raise SystemExit('This host driver does not report CUDA 13 support. Choose a GPU host/template supporting CUDA 13; no host driver will be changed by this script.')
root=pathlib.Path(os.environ['WAN22_DIR']).resolve()
if root in (pathlib.Path('/'),pathlib.Path('/opt'),pathlib.Path('/workspace'),pathlib.Path('/root')): raise SystemExit('Use a dedicated installation directory, not a system root.')
if root.exists() and any(root.iterdir()) and not (root/'.wan22-v2v-managed').exists(): raise SystemExit('Installation directory already contains unmanaged files; choose a different WAN22_DIR.')
root.mkdir(parents=True,exist_ok=True)
if shutil.disk_usage(root).free<50*1024**3 and not (root/'.wan22-v2v-managed').exists(): raise SystemExit('At least 50 GiB free is required (150GB container disk recommended).')
(root/'.wan22-v2v-managed').touch()
print('Install location:',root,'; free GiB:',round(shutil.disk_usage(root).free/1024**3,1))
PREFLIGHT
mkdir -p "$WAN22_DIR/tmp" "$WAN22_DIR/cache/hf"
export WAN22_DIR WAN22_PORT WAN22_NO_START HF_HOME="$WAN22_DIR/cache/hf" TMPDIR="$WAN22_DIR/tmp"
exec 9>"$WAN22_DIR/install.lock"
flock -n 9 || { echo 'Another Wan22 V2V install is already running.'; exit 1; }
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git ffmpeg python3-venv build-essential libgomp1 curl
if [[ ! -x "$WAN22_DIR/venv/bin/python" ]]; then python3 -m venv "$WAN22_DIR/venv"; fi
PYTHON="$WAN22_DIR/venv/bin/python"
if [[ ! -d "$WAN22_DIR/ComfyUI/.git" ]]; then
  git init "$WAN22_DIR/ComfyUI"
  git -C "$WAN22_DIR/ComfyUI" remote add origin https://github.com/Comfy-Org/ComfyUI.git
fi
COMFY_REV=da8bd08e48deee74d9f6c3bc00aed365b00ec209
if [[ $(git -C "$WAN22_DIR/ComfyUI" rev-parse HEAD 2>/dev/null || true) != "$COMFY_REV" ]]; then
  if [[ -n $(git -C "$WAN22_DIR/ComfyUI" status --porcelain --untracked-files=no) ]]; then echo 'ComfyUI has tracked local edits; not overwriting them.'; exit 1; fi
  git -C "$WAN22_DIR/ComfyUI" fetch --depth 1 origin "$COMFY_REV"
  git -C "$WAN22_DIR/ComfyUI" checkout --detach "$COMFY_REV"
fi
"$PYTHON" -m pip install --upgrade pip
"$PYTHON" -m pip install --index-url https://download.pytorch.org/whl/cu130 torch==2.11.0 torchvision==0.26.0
printf '%s\n' 'torch==2.11.0' 'torchvision==0.26.0' > "$WAN22_DIR/torch-constraints.txt"
"$PYTHON" -m pip install -c "$WAN22_DIR/torch-constraints.txt" -r "$WAN22_DIR/ComfyUI/requirements.txt" huggingface-hub==0.36.0
# VideoHelperSuite provides VHS_VideoCombine and VHS_LoadVideo. Required for V2V.
if [[ ! -d "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/.git" ]]; then
  git clone --depth 1 https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite"
fi
if [[ -f "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/requirements.txt" ]]; then
  "$PYTHON" -m pip install -c "$WAN22_DIR/torch-constraints.txt" -r "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/requirements.txt" || echo 'WARNING: VideoHelperSuite requirements failed; ComfyUI may still start, check VHS nodes on launch.'
fi
# SAM2 video tracking (kijai/ComfyUI-segment-anything-2). No extra pip deps.
if [[ ! -d "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-segment-anything-2/.git" ]]; then
  git clone --depth 1 https://github.com/kijai/ComfyUI-segment-anything-2.git "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-segment-anything-2"
fi
# Florence-2 text grounding (kijai/ComfyUI-Florence2). Finds "woman" and
# "face" in the first frame automatically, so no manual mask points are needed
# (dooble2-style: upload a video + write a prompt).
if [[ ! -d "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-Florence2/.git" ]]; then
  git clone --depth 1 https://github.com/kijai/ComfyUI-Florence2.git "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-Florence2"
fi
if [[ -f "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-Florence2/requirements.txt" ]]; then
  "$PYTHON" -m pip install -c "$WAN22_DIR/torch-constraints.txt" -r "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-Florence2/requirements.txt" || echo 'WARNING: Florence2 requirements failed; check Florence2 nodes on launch.'
fi
"$PYTHON" - <<'CHECKGPU'
import torch
if not torch.cuda.is_available(): raise SystemExit('CUDA initialization failed; models have NOT been downloaded.')
p=torch.cuda.get_device_properties(0)
if p.total_memory<22*1024**3: raise SystemExit('Use a 24GB-class GPU or larger for Wan 2.2 V2V 14B FP8.')
print('GPU:',p.name,'VRAM GiB:',round(p.total_memory/1024**3,2),'torch:',torch.__version__)
CHECKGPU
COMFY="$WAN22_DIR/ComfyUI"
mkdir -p "$COMFY/models/diffusion_models" "$COMFY/models/loras" "$COMFY/models/text_encoders" "$COMFY/models/vae" "$COMFY/models/sam2" "$COMFY/input" "$COMFY/user/default/workflows"
dl() {
  local url="$1" dest="$2" min_bytes="${3:-1000000}"
  mkdir -p "$(dirname "$dest")"
  if [[ -f "$dest" ]] && [[ $(stat -c%s "$dest") -ge "$min_bytes" ]]; then echo "Reuse: $dest"; return 0; fi
  echo "Downloading: $dest"
  echo "  from: $url"
  curl -fL --retry 3 --retry-delay 5 -C - -o "$dest.tmp" -- "$url"
  mv -f "$dest.tmp" "$dest"
  local sz; sz=$(stat -c%s "$dest")
  if [[ "$sz" -lt "$min_bytes" ]]; then echo "ERROR: download too small ($sz bytes): $dest from $url"; exit 1; fi
  echo "  OK: $sz bytes"
}
# --- Base model: Civitai 2053259, NSFW FAST MOVE V2 FP8 H/L, version 2477539 / 2477548 ---
CIVI_Q=""
if [[ -n "$CIVITAI_TOKEN" ]]; then CIVI_Q="?token=$CIVITAI_TOKEN"; fi
dl "https://civitai.com/api/download/models/2477539${CIVI_Q}" "$COMFY/models/diffusion_models/wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H.safetensors" 10000000000
dl "https://civitai.com/api/download/models/2477548${CIVI_Q}" "$COMFY/models/diffusion_models/wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8L.safetensors" 10000000000
# --- Text encoder / VAE (Comfy-Org Wan-2.2 repackaged) ---
dl "https://huggingface.co/Comfy-Org/Wan-2.2/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" "$COMFY/models/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" 5000000000
dl "https://huggingface.co/Comfy-Org/Wan-2.2/resolve/main/split_files/vae/wan_2.1_vae.safetensors" "$COMFY/models/vae/wan_2.1_vae.safetensors" 200000000
# --- V2V undress LoRA ---
dl "https://huggingface.co/fahimwork/wan2.2Lora/resolve/main/change_clothes_to_nothing_000012800.safetensors" "$COMFY/models/loras/change_clothes_to_nothing_000012800.safetensors" 200000000
# --- SAM2 tracking model (loader auto-downloads it too if missing) ---
dl "https://huggingface.co/Kijai/sam2-safetensors/resolve/main/sam2.1_hiera_base_plus-fp16.safetensors" "$COMFY/models/sam2/sam2.1_hiera_base_plus-fp16.safetensors" 100000000
# --- Florence-2-base (text grounding: finds "woman" and "face" in frame 1) ---
# The Florence2 loader auto-downloads this snapshot to models/LLM/Florence-2-base
# on first run; pre-download here so the first run does not wait.
"$PYTHON" - <<'FL2DL'
import os
from huggingface_hub import snapshot_download
d = snapshot_download(repo_id="microsoft/Florence-2-base",
                      local_dir=os.environ["WAN22_DIR"] + "/ComfyUI/models/LLM/Florence-2-base",
                      local_dir_use_symlinks=False)
print("Florence-2-base:", d)
FL2DL
if [[ ! -s "$COMFY/models/LLM/Florence-2-base/model.safetensors" ]]; then echo 'ERROR: Florence-2-base model.safetensors missing after download.'; exit 1; fi
echo "  OK: Florence-2-base model.safetensors $(stat -c%s "$COMFY/models/LLM/Florence-2-base/model.safetensors") bytes"
# --- Workflows (masked V2V auto + manual + plain V2V fallback), fetched from the same repo ---
dl "$REPO_RAW/Wan22-V2V-Masked-Auto.json" "$COMFY/user/default/workflows/Wan22-V2V-Masked-Auto.json" 1000
dl "$REPO_RAW/Wan22-V2V-Masked-Auto-API.json" "$WAN22_DIR/Wan22-V2V-Masked-Auto-API.json" 1000
dl "$REPO_RAW/Wan22-V2V-Masked-Manual.json" "$COMFY/user/default/workflows/Wan22-V2V-Masked-Manual.json" 1000
dl "$REPO_RAW/Wan22-V2V-Masked-Manual-API.json" "$WAN22_DIR/Wan22-V2V-Masked-Manual-API.json" 1000
dl "$REPO_RAW/Wan22-V2V-Undress.json" "$COMFY/user/default/workflows/Wan22-V2V-Undress.json" 1000
dl "$REPO_RAW/Wan22-V2V-Undress-API.json" "$WAN22_DIR/Wan22-V2V-Undress-API.json" 1000
# --- Restart script: Pod restart brings back the template proxy on 8188 ---
dl "$REPO_RAW/restart-wan22-8188.sh" "$WAN22_DIR/restart-wan22-8188.sh" 100
chmod +x "$WAN22_DIR/restart-wan22-8188.sh"
cat > "$WAN22_DIR/README.md" <<'WAN22V2V_README'
# Wan 2.2 V2V undress kit (masked) — V2V only

## What it does
Upload a source video, remove the clothes, keep the motion, face and audio.
No manual mask points: Florence-2 finds the person ("woman") and the face
("face") in the first frame automatically, and SAM2 video tracking follows
the person across frames. SetLatentNoiseMask applies the mask to the latent:
only the body is denoised, face and background stay exactly the source
(dooble2-style: upload a video + write a prompt).

## Workflows
- Wan22-V2V-Masked-Auto.json (main): automatic masking, no point clicking.
- Wan22-V2V-Masked-Manual.json (fallback): manual points, if Florence-2
  finds no person/face in the first frame.
- Wan22-V2V-Undress.json (fallback): plain full-frame V2V undress.

## How to run (auto)
1. Start ComfyUI: bash /opt/wan22-v2v/start-comfyui.sh
2. Put your source video at ComfyUI/input/input.mp4 (105 frames max, 20fps).
3. Open Wan22-V2V-Masked-Auto.json. Write the undress prompt (node 6)
   if you want to change it, then Queue Prompt. Output:
   video/wan22_v2v_masked, crf 16, 20fps, audio passed through.
   The mask words are nodes 218 ("woman") and 219 ("face") — change them
   only if Florence-2 points at the wrong person/face.

## Tuning
- Clothes stay -> High sampler (57) start_at_step 2->1->0.
- Mask covers the face -> move the negative point to the face centre.
- Mask misses the body -> move the positive points onto the body.
- Out of memory -> frame_load_cap 105->53/81, or SAM2 keep_model_loaded
  is already false (SAM2 offloads after masking).

## Restart after a Pod reboot
The RunPod template owns port 8188 with an auth proxy + restart loop.
After a reboot run: bash /opt/wan22-v2v/restart-wan22-8188.sh

## Speed
Same FAST MOVE V2 distilled base as the akumaai I2V kit, 8 steps, CFG 1.0.
A ~90-frame V2V run takes a few minutes plus ~1-2 min SAM2 mask tracking.

Total download ~35 GB. Container disk is deleted when the Pod is terminated.
WAN22V2V_README
cat > "$WAN22_DIR/start-comfyui.sh" <<'START'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORT="${WAN22_PORT:-8188}"
"$HERE/venv/bin/python" "$HERE/manage.py" --root "$HERE" --port "$PORT"
START
chmod +x "$WAN22_DIR/start-comfyui.sh"
cat > "$WAN22_DIR/manage.py" <<'MANAGE'
"""Start ComfyUI on the requested port and wait until /object_info answers."""
import argparse,json,subprocess,sys,time,urllib.request,urllib.error
from pathlib import Path
def main():
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--port',type=int,default=8188);a=p.parse_args()
    import os
    env2=os.environ.copy();env2.update({"HF_HOME":str(a.root/'cache/hf'),"PYTHONUNBUFFERED":"1"})
    log=a.root/'comfyui.log'
    with log.open('ab',buffering=0) as f:
        proc=subprocess.Popen([str(a.root/'venv/bin/python'),str(a.root/'ComfyUI/main.py'),'--listen','0.0.0.0','--port',str(a.port),'--disable-auto-launch', '--enable-cors-header'],cwd=a.root/'ComfyUI',env=env2,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
    (a.root/'comfyui.pid').write_text(str(proc.pid))
    for _ in range(180):
        if proc.poll() is not None: raise SystemExit(f'ComfyUI exited. See {log}')
        try:
            with urllib.request.urlopen(f'http://127.0.0.1:{a.port}/object_info',timeout=3) as r: info=json.load(r)
            graph=json.loads((a.root/'Wan22-V2V-Masked-Auto-API.json').read_text())
            missing={n['class_type'] for n in graph.values()}-set(info)
            if missing: raise SystemExit('Missing core nodes: '+', '.join(sorted(missing)))
            print(f'READY: ComfyUI on port {a.port}; V2V masked (auto) core nodes verified. GPU generation remains untested on this Pod.',flush=True)
            return
        except (urllib.error.URLError,TimeoutError,ConnectionError): time.sleep(1)
    raise SystemExit(f'ComfyUI did not become ready within 180s; see {log}')
if __name__=='__main__': main()
MANAGE
cat > "$WAN22_DIR/restart-wan22-8188.sh" <<'RESTART'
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
RESTART
chmod +x "$WAN22_DIR/restart-wan22-8188.sh"
if [[ "$WAN22_NO_START" != 1 ]]; then
  "$WAN22_DIR/start-comfyui.sh"
else
  echo "Install complete. To start ComfyUI: bash $WAN22_DIR/start-comfyui.sh"
fi
printf '\nOpen the Pod HTTP service on port %s. Workflows: Wan22-V2V-Masked-Auto.json, Wan22-V2V-Masked-Manual.json and Wan22-V2V-Undress.json.\n' "$WAN22_PORT"
echo 'Total download ~36 GB (base 2x 13.3 GiB + text encoder ~6.7 GB + VAE ~0.3 GB + undress LoRA ~0.3 GB + SAM2 ~0.2 GB + Florence-2-base ~1 GB).'
echo 'V2V source video: put your video at '"$WAN22_DIR/ComfyUI/input/input.mp4"' (105 frames max, 20fps).'
echo 'Auto workflow: upload the video, write the prompt (node 6), Queue Prompt — no mask points needed.'
echo 'Output videos: '"$WAN22_DIR/ComfyUI/output"
echo 'ComfyUI log: '"$WAN22_DIR/comfyui.log"
echo 'Container disk is deleted when the Pod is terminated. Jupyter/FileBrowser were not restarted.'
