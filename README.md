# AI Metadata Injector & Inspector

A macOS desktop utility and Python tool to inspect, edit, and inject AI generation metadata into images.

Compatible with:
- **Civitai On-Site Generator (ComfyUI / SDXL)**: Stores complete node execution graphs in JPEG EXIF `UserComment` or PNG `prompt` chunk.
- **Automatic1111 / Stable Diffusion WebUI**: Classic plain-text generation parameters (Positive Prompt, Negative Prompt, Steps, Sampler, CFG, Seed, Model).

## Features
- **In-App Inspector:** View full embedded metadata from any JPEG, PNG, or WebP image in a scrollable, formatted multi-line viewer.
- **Civitai Node Graph Editor:** View, edit, and format the exact ComfyUI JSON graph embedded by Civitai.
- **Seed Randomizer & JSON Validator:** Easily randomize seeds and validate JSON syntax before saving.
- **Double-clickable macOS App:** Packaged as `AI Metadata Injector.app`.

## Requirements
- Python 3.8+
- Pillow (`pip install Pillow`)
- piexif (`pip install piexif`)

## Usage
Run the GUI app directly:
```bash
python3 app.py
```
Or double-click `AI Metadata Injector.app` on macOS.

## License
This project is licensed under the [GNU General Public License v3.0](LICENSE).
