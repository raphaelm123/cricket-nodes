"""Builds dist/cricket-<version>.rbz, which SketchUp installs from its Extension Manager."""
import pathlib, re, zipfile

root = pathlib.Path(__file__).resolve().parent.parent
version = re.search(r"VERSION = '([^']+)'", (root / "cricket/engine.rb").read_text("utf8")).group(1)
PARTS = {".rb", ".json", ".js", ".css", ".html", ".svg", ".png", ".dll"}  # what the plugin itself needs
out = root / "dist" / f"cricket-{version}.rbz"
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.write(root / "cricket.rb", "cricket.rb")
    z.write(root / "LICENSE", "cricket/LICENSE.txt")
    for f in sorted((root / "cricket").rglob("*")):
        if f.is_file() and f.suffix in PARTS and not f.name.startswith("."):
            z.write(f, f.relative_to(root).as_posix())
print(out, f"{out.stat().st_size / 1024:.0f} KB")
