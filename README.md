# AI Metadata Injector & Inspector

A native macOS application and cross-platform Python tool to inspect, edit, and inject AI generation metadata into images.

Compatible with:
- **Civitai On-Site Generator (ComfyUI / SDXL)**: Stores complete node execution graphs in JPEG EXIF `UserComment` or PNG `prompt` chunk.
- **Automatic1111 / Stable Diffusion WebUI**: Classic plain-text generation parameters (Positive Prompt, Negative Prompt, Steps, Sampler, CFG, Seed, Model).

---

## Native macOS App (`AI Metadata Injector.app`)

Built natively for macOS (Apple Silicon & Intel) with modern Apple AppKit design:
- **Minimal Drag & Drop Landing Zone:** Clean, uncluttered interface on launch — only the drop zone is visible until an image is loaded.
- **Automatic AI Metadata Inspection:** Instant detection with a green checkmark badge (`✓ AI Metadata Found`) and a scrollable, copyable code viewer.
- **Civitai Node Graph Editor:** Edit, randomize seeds (`🎲`), format JSON, and load detected metadata with one click.
- **Custom Mac Icon:** Custom icon packaged in high-DPI `.icns`.
- **Zero Runtime Dependencies:** Native AppKit + ImageIO + zlib (no Python or third-party libraries required).

### Launching on Mac:
Double-click `AI Metadata Injector.app` in Finder.

---

## Cross-Platform Python Tool (`app.py`)

For non-Mac users or command-line workflows:
- Requires Python 3.8+ with Pillow and piexif (`pip install Pillow piexif`).
- Run via terminal:
  ```bash
  python3 app.py
  ```

---

## License
This project is licensed under the [GNU General Public License v3.0](LICENSE).
