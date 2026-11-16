import os
import json
from PIL import Image, PngImagePlugin
import piexif
import piexif.helper

# The exact Civitai ComfyUI Node Graph structure
CIVITAI_COMFYUI_GRAPH = {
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
    "resource-stack-2": {
        "class_type": "LoraLoader",
        "inputs": {
            "lora_name": "urn:air:sdxl:lora:civitai:2620818@2942481",
            "strength_model": 0.6,
            "strength_clip": 1,
            "model": ["resource-stack-1", 0],
            "clip": ["resource-stack-1", 1]
        }
    },
    "6": {
        "class_type": "smZ CLIPTextEncode",
        "inputs": {
            "text": "(((mouth focus))), laughing, cute face, big eyes,\n\nblack background,\n\nExpressiveh, simple background, black background,\ncomic, comic panels, speech bubbles\ngreyscale, monochrome, clean line art, lineart, \nmanga art style, black and white , multiple panels,\n\n1girl, anthro pig, anthro swine, futanari, anthro, female pig, wet skin, bald, flappy ears, pig ears,\npiercing, lip piercing, eyebrow piercing, mascara, \n\nblack background,\nclean line art,\ncomic panels, manga page, hearts, speedlines\nsimple background, white background,\ncomic, black and white, monochrome,\nclean line art, thick outline,",
            "parser": "A1111",
            "text_g": "",
            "text_l": "",
            "ascore": 2.5,
            "width": 0,
            "height": 0,
            "crop_w": 0,
            "crop_h": 0,
            "target_width": 0,
            "target_height": 0,
            "smZ_steps": 1,
            "mean_normalization": True,
            "multi_conditioning": True,
            "use_old_emphasis_implementation": False,
            "with_SDXL": False,
            "clip": ["resource-stack-2", 1]
        },
        "_meta": {"title": "Positive"}
    },
    "7": {
        "class_type": "smZ CLIPTextEncode",
        "inputs": {
            "text": "black hair, short hair, girl with hair, anthro hair, latex cock, bad quality sketch, girl with hair, hair, pig with hair, anthro with hair, short hair, blonde hair, brown hair, long hair, short hair, pussy, Black feathers, Disfigurement, poorly drawn fingers, poorly drawn hands, disfigured face, disfigured body, disfigured hands, disfigured fingers, disfigured body, extra limbs, extra fingers, extra legs, blurring, watermark, patreon username.",
            "parser": "A1111",
            "text_g": "",
            "text_l": "",
            "ascore": 2.5,
            "width": 0,
            "height": 0,
            "crop_w": 0,
            "crop_h": 0,
            "target_width": 0,
            "target_height": 0,
            "smZ_steps": 1,
            "mean_normalization": True,
            "multi_conditioning": True,
            "use_old_emphasis_implementation": False,
            "with_SDXL": False,
            "clip": ["resource-stack-2", 1]
        },
        "_meta": {"title": "Negative"}
    },
    "17": {
        "class_type": "LoadImage",
        "inputs": {
            "image": "urn:air:other:other:orchestrator:blob@50503063be799149f24b8b5f8b0beba1.jpg",
            "upload": "image"
        },
        "_meta": {"title": "Image Load"}
    },
    "18": {
        "class_type": "VAEEncode",
        "inputs": {
            "pixels": ["17", 0],
            "vae": ["resource-stack", 2]
        },
        "_meta": {"title": "VAE Encode"}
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
            "model": ["resource-stack-2", 0],
            "positive": ["6", 0],
            "negative": ["7", 0],
            "latent_image": ["18", 0]
        },
        "_meta": {"title": "KSampler"}
    },
    "13": {
        "class_type": "VAEDecode",
        "inputs": {
            "samples": ["11", 0],
            "vae": ["resource-stack", 2]
        },
        "_meta": {"title": "VAE Decode"}
    },
    "12": {
        "class_type": "SaveImage",
        "inputs": {
            "filename_prefix": "ComfyUI",
            "format": "jpeg",
            "images": ["13", 0]
        },
        "_meta": {"title": "Save Image"}
    },
    "extra": {
        "airs": [
            "urn:air:other:other:orchestrator:blob@50503063be799149f24b8b5f8b0beba1.jpg",
            "urn:air:sdxl:checkpoint:civitai:503815@2792241",
            "urn:air:sdxl:lora:civitai:448964@499929",
            "urn:air:sdxl:lora:civitai:2620818@2942481"
        ]
    }
}

def inject_civitai_comfyui_jpeg(input_path: str, output_path: str, graph_data: dict):
    """Embeds the exact Civitai ComfyUI JSON graph into the image's EXIF UserComment."""
    json_str = json.dumps(graph_data)
    with Image.open(input_path) as img:
        if img.mode != "RGB":
            img = img.convert("RGB")
        user_comment = piexif.helper.UserComment.dump(json_str, encoding="unicode")
        exif_dict = {"0th": {}, "Exif": {piexif.ExifIFD.UserComment: user_comment}, "GPS": {}, "1st": {}}
        exif_bytes = piexif.dump(exif_dict)
        img.save(output_path, "JPEG", quality=95, exif=exif_bytes)
    print(f"[✓] Wrote image with Civitai ComfyUI graph: {output_path}")

if __name__ == "__main__":
    src = "/Users/dw2022/.gemini/antigravity/scratch/ai_metadata_injector/pig_comic_with_ai_metadata.jpg"
    out = "/Users/dw2022/.gemini/antigravity/scratch/ai_metadata_injector/pig_comic_civitai_exact.jpg"
    inject_civitai_comfyui_jpeg(src, out, CIVITAI_COMFYUI_GRAPH)
