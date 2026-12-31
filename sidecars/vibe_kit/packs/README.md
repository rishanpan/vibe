# Built-in asset packs

Vibe ships a set of free asset packs so projects can use ready-made models,
materials and characters without linking any account. Every asset in these
packs is released under CC0 1.0 (public domain), so it can be used in
personal and commercial games and redistributed.

The pack files are not stored in this repository. They are downloaded from
their original sources by `scripts/fetch_packs.py`:

```
python3 scripts/fetch_packs.py                 # download all packs
python3 scripts/fetch_packs.py nature city     # only some packs
python3 scripts/fetch_packs.py --list          # show pack ids
python3 scripts/fetch_packs.py --include-optional   # also very large tree scans
```

By default the packs are written to `vibe-packs/` in the repository folder,
which is gitignored. Use `--out` to choose another folder. Only the Python
standard library is required. Interrupted downloads can be resumed by running
the script again; files that are already present are skipped.

## Layout

```
vibe-packs/
  index.json                 list of installed packs
  nature/
    manifest.json
    polyhaven/<asset>/...    glTF + .bin + textures (2K)
    ambientcg/<asset>/...    2K PBR maps
    kenney/<kit>/...         GLB models
    quaternius/<kit>/...     glTF models
  castle/
  city/
  characters/
  materials/
```

`sources.json` in this folder lists what each pack downloads.

## Manifest

Each `manifest.json` has the pack `id`, `name`, `license`, `authors` and an
`assets` array. Each asset entry contains:

| field   | meaning |
|---------|---------|
| id      | unique id, `<source>/<pack or asset>` |
| name    | display name |
| type    | `model`, `material`, `character` or `animation_library` |
| file    | main file, relative to the pack folder |
| maps    | for materials: `diff`, `nor_gl`, `arm` or `rough`/`ao`, `disp` |
| license | `CC0-1.0` |
| author  | creator, with scanning authors where the source lists them |
| source, source_url | page of the asset at the original source |
| tags    | search tags |
| lods    | level 0 is the downloaded file; scanned trees also reference existing distant impostors |

## Using the packs

`sidecars/vibe_kit/vibe_packs.gd` (`VibePacks`) lists packs, searches assets,
instantiates models and builds materials from the manifests.

`sidecars/addons/vibe_packs` is an editor plugin that adds a **Packs** dock.
Copy `sidecars/addons/vibe_packs` to the project's `addons/` folder and
`sidecars/vibe_kit` to `res://vibe_kit/`, then enable "Vibe Asset Packs" in
Project Settings > Plugins. Double-clicking a model adds it to the open scene;
double-clicking a material adds a small plane with that material.

The packs folder is looked up from the `VIBE_PACKS_DIR` environment variable,
then `res://vibe-packs`, the project folder, the folder of the Vibe executable,
and finally `user://vibe-packs`.

## Packs

- **nature**: photoscanned trees, rocks, grass and ground cover from Poly Haven,
  stylized nature models from Kenney and Quaternius, ground textures.
- **castle**: Kenney Castle Kit, Fantasy Town Kit and Graveyard Kit, Quaternius
  Medieval Village MegaKit and Fantasy Props MegaKit, photoscanned fort pieces,
  stone, brick and cobble materials.
- **city**: Quaternius Downtown City MegaKit, Kenney city, road, car and
  furniture kits, photoscanned street props, asphalt and concrete materials.
- **characters**: Quaternius Universal Base Characters (male and female, rigged),
  Universal Animation Library Standard (same skeleton), Kenney Mini Characters.
- **materials**: 2K PBR materials from ambientCG and Poly Haven.

Credits are listed in `THIRD_PARTY_ASSETS/NOTICE`.

Copies of the generated manifests are stored in sidecars/vibe_kit/packs/manifests/.
Pass --save-manifests to the fetch script to refresh them after downloading.

The download folder contains an empty .gdignore file because packs are loaded
directly from disk. This prevents the editor from importing every downloaded file.
