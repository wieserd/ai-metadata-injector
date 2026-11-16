#!/usr/bin/env python3
import os
import sys
import json
import random
import tkinter as tk
from tkinter import ttk, filedialog, messagebox
from PIL import Image, PngImagePlugin
import piexif
import piexif.helper

DEFAULT_COMFY_TEMPLATE = {
    "resource-stack": {
        "class_type": "CheckpointLoaderSimple",
        "inputs": {
            "ckpt_name": "urn:air:sdxl:checkpoint:civitai:503815@2792241"
        }
    },
    "resource-stack-1": {
        "class_type": "LoraLoader",
        "inputs": {
            "lora_name": "urn:air:sdxl:lora:civitai:448964@499929",
            "strength_model": 0.8,
            "strength_clip": 1,
            "model": ["resource-stack", 0],
            "clip": ["resource-stack", 1]
        }
    },
    "6": {
        "class_type": "smZ CLIPTextEncode",
        "inputs": {
            "text": "manga page, comic panels, clean line art, monochrome, cute character",
            "parser": "A1111",
            "clip": ["resource-stack-1", 1]
        },
        "_meta": {"title": "Positive"}
    },
    "7": {
        "class_type": "smZ CLIPTextEncode",
        "inputs": {
            "text": "ugly, deformed, bad quality, blurry, extra limbs",
            "parser": "A1111",
            "clip": ["resource-stack-1", 1]
        },
        "_meta": {"title": "Negative"}
    },
    "11": {
        "class_type": "KSampler",
        "inputs": {
            "sampler_name": "euler_ancestral",
            "scheduler": "normal",
            "seed": 534624845,
            "steps": 25,
            "cfg": 3.5,
            "denoise": 0.91,
            "model": ["resource-stack-1", 0],
            "positive": ["6", 0],
            "negative": ["7", 0],
            "latent_image": ["18", 0]
        },
        "_meta": {"title": "KSampler"}
    },
    "12": {
        "class_type": "SaveImage",
        "inputs": {
            "filename_prefix": "ComfyUI",
            "format": "jpeg"
        },
        "_meta": {"title": "Save Image"}
    },
    "extra": {
        "airs": [
            "urn:air:sdxl:checkpoint:civitai:503815@2792241",
            "urn:air:sdxl:lora:civitai:448964@499929"
        ]
    }
}

class AIMetadataApp(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("AI Metadata Injector & Inspector")
        self.geometry("760x860")
        self.minsize(680, 700)
        
        self.selected_file_path = None
        self._build_ui()
        
    def _build_ui(self):
        # 1. Source Image Frame
        file_frame = ttk.LabelFrame(self, text=" 1. Source Image ", padding=10)
        file_frame.pack(fill="x", padx=12, pady=(8, 4))
        
        file_top = ttk.Frame(file_frame)
        file_top.pack(fill="x")
        
        self.file_label = ttk.Label(file_top, text="No image selected", foreground="gray")
        self.file_label.pack(side="left", fill="x", expand=True)
        
        browse_btn = ttk.Button(file_top, text="Select Image...", command=self.browse_file)
        browse_btn.pack(side="right", padx=(6, 0))
        
        inspect_btn = ttk.Button(file_top, text="🔍 Inspect Metadata", command=self.inspect_current)
        inspect_btn.pack(side="right")
        
        # 2. In-App Inspected Metadata Multi-line Text Area
        inspect_frame = ttk.LabelFrame(self, text=" Inspected Metadata (from selected image) ", padding=8)
        inspect_frame.pack(fill="both", expand=False, padx=12, pady=4)
        
        # Toolbar above inspect text
        insp_bar = ttk.Frame(inspect_frame)
        insp_bar.pack(fill="x", pady=(0, 4))
        
        self.insp_status_lbl = ttk.Label(insp_bar, text="Ready to inspect.", foreground="#555")
        self.insp_status_lbl.pack(side="left")
        
        copy_btn = ttk.Button(insp_bar, text="Copy to Clipboard", command=self.copy_inspected)
        copy_btn.pack(side="right", padx=(4, 0))
        
        load_btn = ttk.Button(insp_bar, text="⬇ Load into Editor Below", command=self.load_inspected_into_editor)
        load_btn.pack(side="right")
        
        # Multi-line Text Box with scrollbars
        text_container = ttk.Frame(inspect_frame)
        text_container.pack(fill="both", expand=True)
        
        self.inspect_text = tk.Text(
            text_container,
            height=8,
            wrap="none",
            font=("Courier", 11),
            bg="#fdfdfd",
            fg="#222"
        )
        scroll_y = ttk.Scrollbar(text_container, orient="vertical", command=self.inspect_text.yview)
        scroll_x = ttk.Scrollbar(text_container, orient="horizontal", command=self.inspect_text.xview)
        self.inspect_text.configure(xscrollcommand=scroll_x.set, yscrollcommand=scroll_y.set)
        
        scroll_y.pack(side="right", fill="y")
        scroll_x.pack(side="bottom", fill="x")
        self.inspect_text.pack(fill="both", expand=True)
        self.inspect_text.insert("1.0", "Select an image and click '🔍 Inspect Metadata' to view its AI metadata here...")

        # 3. Format Mode Notebook (Civitai ComfyUI JSON vs A1111 Plaintext)
        mode_frame = ttk.LabelFrame(self, text=" 2. AI Metadata to Inject ", padding=8)
        mode_frame.pack(fill="both", expand=True, padx=12, pady=4)
        
        self.notebook = ttk.Notebook(mode_frame)
        self.notebook.pack(fill="both", expand=True)
        
        # Tab A: ComfyUI / Civitai Node Graph JSON
        self.tab_comfy = ttk.Frame(self.notebook, padding=6)
        self.notebook.add(self.tab_comfy, text="Civitai ComfyUI Graph (JSON)")
        self._build_comfy_tab()
        
        # Tab B: Automatic1111 Classic Format
        self.tab_a1111 = ttk.Frame(self.notebook, padding=6)
        self.notebook.add(self.tab_a1111, text="Automatic1111 (Classic Plain Text)")
        self._build_a1111_tab()
        
        # 4. Export Frame
        export_frame = ttk.LabelFrame(self, text=" 3. Export Options ", padding=8)
        export_frame.pack(fill="x", padx=12, pady=(4, 8))
        
        self.output_format = tk.StringVar(value="jpg")
        fmt_frame = ttk.Frame(export_frame)
        fmt_frame.pack(fill="x")
        ttk.Radiobutton(fmt_frame, text="JPEG (Stored in EXIF UserComment - Civitai On-Site format)", variable=self.output_format, value="jpg").pack(anchor="w")
        ttk.Radiobutton(fmt_frame, text="PNG (Stored in PNG text chunks)", variable=self.output_format, value="png").pack(anchor="w")
        
        inject_btn = ttk.Button(export_frame, text="🚀 Inject AI Metadata & Save Image...", command=self.inject_and_save)
        inject_btn.pack(fill="x", pady=(6, 0))

    def _build_comfy_tab(self):
        desc = ttk.Label(self.tab_comfy, text="Node graph JSON format embedded by Civitai on-site generator.", foreground="#555")
        desc.pack(anchor="w", pady=(0, 2))
        
        bar = ttk.Frame(self.tab_comfy)
        bar.pack(fill="x", pady=2)
        ttk.Button(bar, text="Reset to Civitai SDXL Template", command=self.reset_comfy_template).pack(side="left")
        ttk.Button(bar, text="Randomize Seed", command=self.randomize_comfy_seed).pack(side="left", padx=4)
        ttk.Button(bar, text="Format / Validate JSON", command=self.validate_json).pack(side="right")
        
        text_container = ttk.Frame(self.tab_comfy)
        text_container.pack(fill="both", expand=True)
        
        self.comfy_text = tk.Text(text_container, height=10, wrap="none", font=("Courier", 11))
        scroll_y = ttk.Scrollbar(text_container, orient="vertical", command=self.comfy_text.yview)
        scroll_x = ttk.Scrollbar(text_container, orient="horizontal", command=self.comfy_text.xview)
        self.comfy_text.configure(xscrollcommand=scroll_x.set, yscrollcommand=scroll_y.set)
        
        scroll_y.pack(side="right", fill="y")
        scroll_x.pack(side="bottom", fill="x")
        self.comfy_text.pack(fill="both", expand=True)
        
        self.reset_comfy_template()

    def _build_a1111_tab(self):
        ttk.Label(self.tab_a1111, text="Positive Prompt:").pack(anchor="w")
        self.a1111_prompt = tk.Text(self.tab_a1111, height=3, wrap="word", font=("Arial", 11))
        self.a1111_prompt.pack(fill="x", pady=(1, 4))
        self.a1111_prompt.insert("1.0", "manga comic page, monochrome, screentone, cute character")
        
        ttk.Label(self.tab_a1111, text="Negative Prompt:").pack(anchor="w")
        self.a1111_neg = tk.Text(self.tab_a1111, height=2, wrap="word", font=("Arial", 11))
        self.a1111_neg.pack(fill="x", pady=(1, 4))
        self.a1111_neg.insert("1.0", "ugly, deformed, blurry, lowres")
        
        grid = ttk.Frame(self.tab_a1111)
        grid.pack(fill="x", pady=2)
        
        ttk.Label(grid, text="Steps:").grid(row=0, column=0, sticky="w", padx=4, pady=2)
        self.a1111_steps = tk.StringVar(value="25")
        ttk.Entry(grid, textvariable=self.a1111_steps, width=8).grid(row=0, column=1, sticky="w", padx=4, pady=2)
        
        ttk.Label(grid, text="Sampler:").grid(row=0, column=2, sticky="w", padx=4, pady=2)
        self.a1111_sampler = tk.StringVar(value="Euler a")
        ttk.Entry(grid, textvariable=self.a1111_sampler, width=14).grid(row=0, column=3, sticky="w", padx=4, pady=2)
        
        ttk.Label(grid, text="CFG:").grid(row=1, column=0, sticky="w", padx=4, pady=2)
        self.a1111_cfg = tk.StringVar(value="7.0")
        ttk.Entry(grid, textvariable=self.a1111_cfg, width=8).grid(row=1, column=1, sticky="w", padx=4, pady=2)
        
        ttk.Label(grid, text="Seed:").grid(row=1, column=2, sticky="w", padx=4, pady=2)
        self.a1111_seed = tk.StringVar(value="534624845")
        ttk.Entry(grid, textvariable=self.a1111_seed, width=14).grid(row=1, column=3, sticky="w", padx=4, pady=2)

    def reset_comfy_template(self):
        self.comfy_text.delete("1.0", "end")
        self.comfy_text.insert("1.0", json.dumps(DEFAULT_COMFY_TEMPLATE, indent=2))

    def randomize_comfy_seed(self):
        try:
            data = json.loads(self.comfy_text.get("1.0", "end"))
            new_seed = random.randint(100000000, 999999999)
            for node_id, node in data.items():
                if isinstance(node, dict) and node.get("class_type") == "KSampler":
                    if "inputs" in node and "seed" in node["inputs"]:
                        node["inputs"]["seed"] = new_seed
            self.comfy_text.delete("1.0", "end")
            self.comfy_text.insert("1.0", json.dumps(data, indent=2))
        except Exception as e:
            messagebox.showerror("Error", f"Invalid JSON: {e}")

    def validate_json(self):
        try:
            raw = self.comfy_text.get("1.0", "end").strip()
            data = json.loads(raw)
            formatted = json.dumps(data, indent=2)
            self.comfy_text.delete("1.0", "end")
            self.comfy_text.insert("1.0", formatted)
            messagebox.showinfo("Valid JSON", "✓ JSON structure is valid!")
        except Exception as e:
            messagebox.showerror("Invalid JSON", f"Syntax error in JSON:\n{e}")

    def browse_file(self):
        path = filedialog.askopenfilename(
            filetypes=[("Image Files", "*.jpg *.jpeg *.png *.webp *.bmp *.tiff"), ("All Files", "*.*")]
        )
        if path:
            self.selected_file_path = path
            self.file_label.config(text=f"{os.path.basename(path)}  ({path})", foreground="black")
            # Automatically inspect when selected
            self.inspect_current()

    def inspect_current(self):
        if not self.selected_file_path:
            messagebox.showinfo("Inspect", "Please select an image first.")
            return
        
        self.inspect_text.delete("1.0", "end")
        extracted_content = ""
        found_any = False
        
        try:
            with Image.open(self.selected_file_path) as img:
                info_header = f"# File: {os.path.basename(self.selected_file_path)}\n# Format: {img.format} | Dimensions: {img.size[0]}x{img.size[1]}\n\n"
                
                if img.format == "PNG":
                    chunks = []
                    for k in ("parameters", "prompt", "workflow"):
                        if k in img.info:
                            val = img.info[k]
                            # Try pretty printing JSON if possible
                            try:
                                parsed = json.loads(val)
                                val = json.dumps(parsed, indent=2)
                            except Exception:
                                pass
                            chunks.append(f"--- PNG Chunk: '{k}' ---\n{val}\n")
                            found_any = True
                            if not extracted_content:
                                extracted_content = val
                    if chunks:
                        self.inspect_text.insert("1.0", info_header + "\n".join(chunks))
                        self.insp_status_lbl.config(text="✓ Found PNG AI metadata!", foreground="green")
                    else:
                        self.inspect_text.insert("1.0", info_header + "No AI metadata chunks (parameters, prompt, workflow) found in this PNG.")
                        self.insp_status_lbl.config(text="No AI metadata found in PNG.", foreground="orange")
                        
                elif img.format in ("JPEG", "JPG"):
                    user_comment = None
                    try:
                        exif_dict = piexif.load(img.info.get("exif", b""))
                        raw_comment = exif_dict["Exif"].get(piexif.ExifIFD.UserComment)
                        if raw_comment:
                            user_comment = piexif.helper.UserComment.load(raw_comment)
                            found_any = True
                            extracted_content = user_comment
                    except Exception:
                        pass
                    
                    if user_comment:
                        # Try formatting as JSON if applicable
                        try:
                            parsed = json.loads(user_comment)
                            user_comment = json.dumps(parsed, indent=2)
                        except Exception:
                            pass
                        
                        self.inspect_text.insert("1.0", info_header + f"--- EXIF UserComment ---\n{user_comment}")
                        self.insp_status_lbl.config(text="✓ Found EXIF UserComment AI metadata!", foreground="green")
                    else:
                        self.inspect_text.insert("1.0", info_header + "No EXIF UserComment found in this JPEG.")
                        self.insp_status_lbl.config(text="No AI metadata found in JPEG.", foreground="orange")
        except Exception as e:
            self.inspect_text.insert("1.0", f"Error reading image: {e}")
            self.insp_status_lbl.config(text="Error reading image", foreground="red")

    def copy_inspected(self):
        text = self.inspect_text.get("1.0", "end").strip()
        if text:
            self.clipboard_clear()
            self.clipboard_append(text)
            messagebox.showinfo("Copied", "Metadata text copied to clipboard!")

    def load_inspected_into_editor(self):
        text = self.inspect_text.get("1.0", "end").strip()
        if not text:
            return
            
        # Strip header comment lines
        lines = [line for line in text.splitlines() if not line.startswith("# ") and not line.startswith("--- ")]
        cleaned = "\n".join(lines).strip()
        
        # Check if it is JSON
        try:
            data = json.loads(cleaned)
            self.notebook.select(self.tab_comfy)
            self.comfy_text.delete("1.0", "end")
            self.comfy_text.insert("1.0", json.dumps(data, indent=2))
            messagebox.showinfo("Loaded", "✓ Successfully loaded inspected JSON into ComfyUI editor below!")
            return
        except Exception:
            pass
            
        # Check if it has 'Negative prompt:' (A1111 format)
        if "Negative prompt:" in cleaned:
            self.notebook.select(self.tab_a1111)
            parts = cleaned.split("Negative prompt:")
            pos = parts[0].strip()
            rest = parts[1]
            if "Steps:" in rest:
                neg, params = rest.split("Steps:", 1)
                self.a1111_neg.delete("1.0", "end")
                self.a1111_neg.insert("1.0", neg.strip())
            else:
                self.a1111_neg.delete("1.0", "end")
                self.a1111_neg.insert("1.0", rest.strip())
            self.a1111_prompt.delete("1.0", "end")
            self.a1111_prompt.insert("1.0", pos)
            messagebox.showinfo("Loaded", "✓ Loaded prompt and negative prompt into A1111 editor below!")
        else:
            # Just paste into whichever tab is open
            current_tab = self.notebook.index(self.notebook.select())
            if current_tab == 0:
                self.comfy_text.delete("1.0", "end")
                self.comfy_text.insert("1.0", cleaned)
            else:
                self.a1111_prompt.delete("1.0", "end")
                self.a1111_prompt.insert("1.0", cleaned)
            messagebox.showinfo("Loaded", "Loaded raw text into editor below!")

    def inject_and_save(self):
        if not self.selected_file_path:
            messagebox.showerror("Error", "Please select a source image first.")
            return
            
        current_tab = self.notebook.index(self.notebook.select())
        if current_tab == 0:
            raw_json = self.comfy_text.get("1.0", "end").strip()
            try:
                data = json.loads(raw_json)
                meta_string = json.dumps(data)
            except Exception as e:
                messagebox.showerror("JSON Error", f"Cannot inject invalid JSON:\n{e}")
                return
        else:
            with Image.open(self.selected_file_path) as img:
                w, h = img.size
            pos = self.a1111_prompt.get("1.0", "end").strip()
            neg = self.a1111_neg.get("1.0", "end").strip()
            steps = self.a1111_steps.get().strip() or "25"
            sampler = self.a1111_sampler.get().strip() or "Euler a"
            cfg = self.a1111_cfg.get().strip() or "7.0"
            seed = self.a1111_seed.get().strip() or "12345678"
            meta_string = (
                f"{pos}\nNegative prompt: {neg}\n"
                f"Steps: {steps}, Sampler: {sampler}, CFG scale: {cfg}, "
                f"Seed: {seed}, Size: {w}x{h}, Model: civitai_model"
            )

        fmt = self.output_format.get()
        ext = ".jpg" if fmt == "jpg" else ".png"
        save_path = filedialog.asksaveasfilename(
            defaultextension=ext,
            filetypes=[("JPEG Image", "*.jpg")] if fmt == "jpg" else [("PNG Image", "*.png")]
        )
        if not save_path:
            return
            
        try:
            with Image.open(self.selected_file_path) as img:
                if fmt == "png":
                    png_info = PngImagePlugin.PngInfo()
                    if current_tab == 0:
                        png_info.add_text("prompt", meta_string)
                    else:
                        png_info.add_text("parameters", meta_string)
                    img.save(save_path, "PNG", pnginfo=png_info)
                else:
                    if img.mode != "RGB":
                        img = img.convert("RGB")
                    user_comment = piexif.helper.UserComment.dump(meta_string, encoding="unicode")
                    exif_dict = {"0th": {}, "Exif": {piexif.ExifIFD.UserComment: user_comment}, "GPS": {}, "1st": {}}
                    exif_bytes = piexif.dump(exif_dict)
                    img.save(save_path, "JPEG", quality=95, exif=exif_bytes)
            messagebox.showinfo("Success", f"Saved successfully with AI metadata:\n{save_path}")
            # Automatically refresh inspect view
            self.selected_file_path = save_path
            self.file_label.config(text=f"{os.path.basename(save_path)}  ({save_path})", foreground="black")
            self.inspect_current()
        except Exception as e:
            messagebox.showerror("Error", f"Failed to save image:\n{e}")

if __name__ == "__main__":
    app = AIMetadataApp()
    app.mainloop()
