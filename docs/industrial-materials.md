# Industrial material overlays (candidate)
 
Run `python3 scripts/art/generate_industrial_materials.py` from the repository root before opening the Godot editor. CI reconstructs the three small RGBA PNGs before import/export; generated assets are ignored in Git. These are deterministic low-opacity wear overlays (metal, concrete and wood), not a new character atlas or a claim of hand-painted final art. Rendering clips them to existing surface bounds at world scale. Missing local assets preserve the existing procedural art.
 
The Web export includes them in its existing PCK (all_resources). On approved promotion, the same private R2 release workflow delivers the content-addressed PCK; no new public endpoints, tokens or shared-bucket writes. This is not a standalone texture CDN migration. Separate asset publishing may be considered later for large, reusable, approved textures.
 
Review real before/after Chromium captures at game scale. Green generation/import tests do not constitute visual acceptance.
