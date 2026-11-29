# Wan 2.2 V2V undress kit (masked) — V2V only

Separate from the Wan22 Akumaai I2V+V2V kit: this repo installs only what
masked V2V undress needs. No I2V workflows, no I2V LoRAs.

## What it does

Upload a source video, remove the clothes, keep the motion, face and audio.
No manual mask points (dooble2-style: upload a video + write a prompt):
Florence-2 finds the person ("woman") and the face ("face") in the first
frame automatically, and SAM2 video tracking follows the person across
frames. `SetLatentNoiseMask` applies the mask to the latent: only the body
is denoised, face and background stay exactly the source.

## Install (one line, Pod Jupyter Terminal)

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/wan22-v2v-runpod/main/install.sh -o /tmp/install-wan22-v2v.sh && bash /tmp/install-wan22-v2v.sh
```

Total download ~36 GB. Installs to `/opt/wan22-v2v`, port 8188.
Base: `wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H/L`, undress LoRA
`change_clothes_to_nothing` at 1.0, 8 steps, CFG 1.0, euler/simple,
shift 2.0, seed 321652652. SAM2 model `sam2.1_hiera_base_plus-fp16`,
Florence-2-base (~1 GB).

## Workflows

- `Wan22-V2V-Masked-Auto.json` (main): automatic masking, no point clicking.
- `Wan22-V2V-Masked-Manual.json` (fallback): manual points, if Florence-2
  finds no person/face in the first frame.
- `Wan22-V2V-Undress.json` (fallback): plain full-frame V2V undress.

## How to run (auto)

1. Start ComfyUI: `bash /opt/wan22-v2v/start-comfyui.sh`
2. Put your source video at `ComfyUI/input/input.mp4` (105 frames max, 20fps).
3. Open `Wan22-V2V-Masked-Auto.json`. Write the undress prompt (node 6)
   if you want to change it, then Queue Prompt. Output:
   `video/wan22_v2v_masked`, crf 16, 20fps, audio passed through.
   The mask words are nodes 218 ("woman") and 219 ("face") — change them
   only if Florence-2 points at the wrong person/face.

## Tuning

- Clothes stay → High sampler (57) `start_at_step` 2→1→0.
- Mask covers the face → Florence-2 found the wrong face, or use the
  manual workflow and put the negative point on the face centre.
- Mask misses the body → use the manual workflow and put positive points
  on the body.
- Out of memory → `frame_load_cap` 105→53/81.

## Restart after a Pod reboot

The RunPod template owns port 8188 with an auth proxy + restart loop.
After a reboot run: `bash /opt/wan22-v2v/restart-wan22-8188.sh`
