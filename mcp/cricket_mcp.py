"""MCP server for Cricket, visual programming for SketchUp.

Run by an MCP client over stdio:  python cricket_mcp.py
Needs only the `mcp` package (2.x). It talks to SketchUp through the bridge that the Cricket
plugin opens on this computer. When SketchUp is not running, the recipe tools that need no model
use the same engine through Ruby, if Ruby is installed.
"""
from __future__ import annotations

import base64
import json
import math
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Annotated, Any, Literal

from mcp.server.mcpserver import Image, MCPServer
from mcp.server.mcpserver.exceptions import ToolError
from pydantic import Field

ROOT = Path(__file__).resolve().parent.parent
BUILD_TIMEOUT = 240.0
PROBE_TIMEOUT = float(os.environ.get("CRICKET_PROBE_TIMEOUT") or 4)  # how long a SketchUp may take to say hello
NO_SKETCHUP = ("SketchUp is not reachable. Open SketchUp 2027 with the Cricket plugin installed and a model open, "
               "then try again.")
OFFLINE_NOTE = "(Checked without SketchUp, using the same engine.)"

INSTRUCTIONS = """\
Cricket is visual programming for SketchUp 2027, like Grasshopper. A recipe is a graph of nodes stored in a
SketchUp component. It rebuilds whenever a control changes. You write recipes as JSON. Units: millimetres and
degrees. Z is up.

RECIPE FORMAT
  {"name": "...", "nodes": [{"id": "a", "type": "slider", "label": "Height", "publish": true, "inputs": {...}}]}
- type is a node id from find_nodes. id is your own short name (letters, digits, _). Leave positions out: layout is automatic.
- An input is a value or a wire. "@a.points" wires in output points of node a; "@a" means its first output.
  ["@a", "@b.mesh"] joins several wires into one list. Inputs you leave out keep their default.
- Points and vectors are [x, y, z]. A plane is a point, {"origin": [0,0,0], "normal": [0,0,1]}, or a wire.
  A number wired into a vector input means that far up (Z). Colours are "#rrggbb" or a SketchUp material name.

LISTS (lists do the work of loops)
- An input marked "list of x" takes the whole list. One marked "x" takes one: give it a list and the node runs
  once per item and returns a list. A list of lists runs row by row and stays a list of lists.
- One value is reused for every item. Two lists used together must have the same length: item 1 goes with item 1.
  So wire counts from one shared slider. For every combination of two lists use cross.
- divide_curve with count 10 on an open curve gives 11 points (10 on a closed one).

HOW TO WORK
1. status. 2. find_nodes for each step of the idea (several short searches); list_examples if you want a model to follow.
3. check_recipe until there are no errors and the parts have the size you expect. 4. create_component. 5. screenshot, look
critically, then refine with edit_recipe or set_values. Use inspect_node when a result surprises you. Never create a second
component to fix the first. Tell the user which controls they can change; they appear in Entity Info.

GOOD HABITS
- Many equal things: make ONE shape at the origin and use place (shape, planes, scale, turn, colours): thousands stay light.
- End with one output node per kind of part, each with its name and material. Then only outputs are shown.
- Publish the 3 to 8 sliders, toggles, choices and curves (curve_map) a person would want to change: "publish": true, a clear
  label, sensible min, max and step, unit "mm" for lengths. Derive everything else with formula.
- Vary things smoothly: use a 0..1 value (divide_curve.t, attractor.strength, grid_index.u) with remap, curve_map or formula.

EXAMPLE: a wavy fence with twisting posts
```json
{"name": "Twisting fence", "nodes": [
  {"id": "count", "type": "slider", "label": "Posts", "publish": true, "inputs": {"value": 40, "min": 5, "max": 120}},
  {"id": "height", "type": "slider", "label": "Height", "publish": true, "inputs": {"value": 1200, "min": 500, "max": 2500, "unit": "mm"}},
  {"id": "path", "type": "wave", "inputs": {"from": [0, 0, 0], "to": [6000, 0, 0], "amplitude": 500, "waves": 1.5, "direction": [0, 1, 0]}},
  {"id": "spots", "type": "divide_curve", "inputs": {"curve": "@path", "count": "@count"}},
  {"id": "turn", "type": "formula", "inputs": {"formula": "x * 180", "x": "@spots.t"}},
  {"id": "post", "type": "box", "inputs": {"width": 120, "depth": 30, "height": "@height"}},
  {"id": "posts", "type": "place", "inputs": {"shape": "@post", "planes": "@spots.points", "turn": "@turn"}},
  {"id": "top", "type": "move", "inputs": {"geometry": "@path", "by": "@height"}},
  {"id": "rail", "type": "pipe", "inputs": {"curve": "@top", "radius": 40}},
  {"id": "out_posts", "type": "output", "inputs": {"geometry": "@posts", "name": "Posts", "material": "#c8a26a"}},
  {"id": "out_rail", "type": "output", "inputs": {"geometry": "@rail", "name": "Rail", "material": "#3b4652"}}
]}
```

SPECIAL JOBS (find_nodes tells more)
- Organic, blended or cut solids, lattices: Fields nodes, then one field_mesh, step below the thinnest wall. Rounded edges: round_edges.
  Exact cuts: solid_subtract, solid_join, solid_common. Round holes: drill, last, after field_mesh. Timber frames: timber_joints.
- Things already in the model: model_geometry, then in edit_recipe {"op": "pick", "id": "src"} (what the user selected) or with
  "names": ["Chair"] (top level). Everything on a tag, also what is drawn later: tagged_geometry. "mode": "add", "remove" or "clear" changes the list. Its components output into place copies the user's own furniture or modules, materials and all. field_wrap makes a tight skin around them.
- Shells, sails: form_find. Ornament on a surface: morph_to_surface. Turned shape: profile into revolve (profile gives a curve,
  curve_map gives numbers). Glass: see_through on output. Fewer faces: merge_flat_faces. Metal, gloss, lamps that glow in Enscape: material.
- Cutting from sheet: unroll or slab, label, nest, cut_file (finds true circles and arcs), then the tool save_cut_file (DXF, SVG). Making it for real: how_made (one per way of making) into part_drawings, drawing_set and export; then the tool save_pack. Own sizes: dimension, dimension_angle, dimension_points.
- Only when no nodes will do: a node in Ruby, op write_node in edit_recipe. It runs after the user has read it and pressed Allow.
- Excel or CSV: table_file with op table, then table_column. Lists of different lengths: match_lists. Images: picture, then picture_at (brightness, for sizes), picture_relief or trace_picture. Load it with {"op": "picture", "id": "photo", "file": "C:/full/cat.jpg"}; never write image data yourself. Settings can be saved: op save_state.
- analyse_frame (beta) compares frames of bars. Always say it is for comparing ideas, not for structural design.
"""


# ---- talking to SketchUp ---------------------------------------------------------------------

class NoSketchUp(Exception):
    """No bridge can be used. The message says why."""


def process_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":  # os.kill(pid, 0) would end the process on Windows
        import ctypes
        k = ctypes.windll.kernel32
        k.OpenProcess.restype = ctypes.c_void_p
        h = k.OpenProcess(0x1000, False, pid)
        if not h:
            return k.GetLastError() == 5  # access denied: it exists
        code = ctypes.c_ulong()
        ok = k.GetExitCodeProcess(ctypes.c_void_p(h), ctypes.byref(code))
        k.CloseHandle(ctypes.c_void_p(h))
        return bool(ok) and code.value == 259
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


class Bridge:
    """Finds the newest SketchUp that answers. Opens one connection per request, so a
    restarted SketchUp is picked up by itself."""

    READS = {"status", "nodes", "components", "get", "check", "inspect", "examples", "screenshot"}

    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.good: tuple | None = None
        self.count = 0
        self.specs: tuple[tuple, list, float] | None = None

    @staticmethod
    def folder() -> Path:
        base = os.environ.get("LOCALAPPDATA") or tempfile.gettempdir()
        return Path(base) / "cricket" / "bridges"

    def entries(self) -> list[dict]:
        found = []
        for f in self.folder().glob("*.json"):
            try:
                e = json.loads(f.read_text("utf-8"))
                e = {"port": int(e["port"]), "pid": int(e["pid"]), "token": str(e["token"]), "started": float(e.get("started") or 0)}
            except (OSError, ValueError, KeyError, TypeError):
                continue
            if process_alive(e["pid"]):
                found.append(e)
        return sorted(found, key=lambda e: -e["started"])

    def call(self, method: str, params: dict | None = None, timeout: float = BUILD_TIMEOUT) -> Any:
        params = {k: v for k, v in (params or {}).items() if v is not None}
        with self.lock:
            entry = self.find()
            try:
                reply = self.send(entry, method, params, timeout)
            except TimeoutError:
                raise ToolError(f"SketchUp did not answer within {timeout:.0f} seconds. It may still be working, or a dialog box "
                                "may be open in it. Close any dialog, then look with list_components before trying again.") from None
            except OSError:
                self.good = None
                if method not in self.READS:
                    raise ToolError("The connection to SketchUp was lost while it was working, so this may or may not have been "
                                    "done. Check with list_components.") from None
                entry = self.find()
                try:
                    reply = self.send(entry, method, params, timeout)
                except OSError:
                    self.good = None
                    raise NoSketchUp("The connection to SketchUp was lost. " + NO_SKETCHUP) from None
        if not reply.get("ok"):
            if reply.get("error") == "Wrong token":
                self.good = None
            raise ToolError(str(reply.get("error") or "SketchUp gave no reason"))
        return reply.get("result")

    def find(self) -> dict:
        entries = self.entries()
        for e in entries:
            if self.key(e) == self.good:
                return e
        busy = False
        for e in entries:
            try:
                if self.send(e, "status", {}, PROBE_TIMEOUT).get("ok"):
                    self.good = self.key(e)
                    return e
            except TimeoutError:
                busy = True
            except OSError:
                pass
        if busy:
            raise NoSketchUp("SketchUp is open but not answering. Close any dialog box in it, or wait until it has finished, "
                             "then try again.")
        raise NoSketchUp(NO_SKETCHUP)

    def windows(self) -> list[dict]:
        """Every SketchUp window with Cricket that answers: its entry and its model."""
        with self.lock:
            out = []
            for e in self.entries():
                try:
                    r = self.send(e, "status", {}, PROBE_TIMEOUT)
                except OSError:  # includes a time-out: that window is busy or has gone
                    continue
                if r.get("ok"):
                    out.append({"entry": e, "model": str(r["result"].get("model") or ""), "current": self.key(e) == self.good})
            return out

    def use(self, model: str) -> None:
        """Work in the window that shows this model from now on. A port number picks one of two models with the same name."""
        found = self.windows()
        want = model.strip().lower().removesuffix(".skp")
        hits = [w for w in found if want in (w["model"].lower(), str(w["entry"]["port"]))]
        if len(hits) != 1:
            names = ", ".join(f"'{w['model']}' ({w['entry']['port']})" for w in found) or "none"
            raise ToolError((f"There is no open window with the model '{model}'." if not hits else f"{len(hits)} windows show '{model}': use the number instead.")
                            + f" Open now: {names}")
        self.good = self.key(hits[0]["entry"])

    @staticmethod
    def key(e: dict) -> tuple:
        return e["port"], e["pid"], e["token"]

    def send(self, entry: dict, method: str, params: dict, timeout: float) -> dict:
        self.count += 1
        line = json.dumps({"id": self.count, "token": entry["token"], "method": method, "params": params}) + "\n"
        end = time.monotonic() + timeout
        with socket.create_connection(("127.0.0.1", entry["port"]), timeout=min(3.0, timeout)) as s:
            s.settimeout(timeout)
            s.sendall(line.encode())
            data = bytearray()
            while b"\n" not in data[-65536:]:
                left = end - time.monotonic()
                if left <= 0:
                    raise TimeoutError
                s.settimeout(left)
                more = s.recv(1 << 16)
                if not more:
                    raise ConnectionError("closed")
                data += more
        try:
            reply = json.loads(data)
        except ValueError:
            raise ConnectionError("not a Cricket bridge") from None
        if not isinstance(reply, dict):
            raise ConnectionError("not a Cricket bridge")
        return reply


bridge = Bridge()


# ---- the engine without SketchUp ---------------------------------------------------------------

def engine(method: str, params: dict | None = None, timeout: float = BUILD_TIMEOUT) -> Any:
    ruby = shutil.which("ruby")
    script = ROOT / "mcp" / "offline.rb"
    if not ruby or not script.exists():
        raise ToolError(NO_SKETCHUP + " (Without SketchUp, recipes can still be checked if Ruby is installed, but it was not found.)")
    try:
        p = subprocess.run([ruby, str(script)], input=json.dumps({"method": method, "params": params or {}}).encode(),
                           capture_output=True, timeout=timeout, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    except subprocess.TimeoutExpired:
        raise ToolError(f"This recipe took more than {timeout:.0f} seconds. Use fewer items or simpler shapes.") from None
    try:
        reply = json.loads(p.stdout.decode("utf-8"))
    except ValueError:
        raise ToolError("The Cricket engine could not start: " + p.stderr.decode("utf-8", "replace").strip()[:300]) from None
    if not reply.get("ok"):
        raise ToolError(reply.get("error", "The Cricket engine failed"))
    return reply["result"]


_offline_specs: tuple[float, list] | None = None


def node_specs() -> tuple[list[dict], bool]:
    """Every node type, and whether they came from a running SketchUp."""
    global _offline_specs
    try:
        with bridge.lock:
            key = Bridge.key(bridge.find())
        if not bridge.specs or bridge.specs[0] != key or time.monotonic() - bridge.specs[2] > 60:  # a person may add nodes of their own
            bridge.specs = (key, bridge.call("nodes", timeout=15), time.monotonic())
        return bridge.specs[1], True
    except NoSketchUp:
        stamp = max((f.stat().st_mtime for f in (ROOT / "cricket").rglob("*.rb")), default=0.0)
        if not _offline_specs or _offline_specs[0] != stamp:
            _offline_specs = (stamp, engine("nodes", timeout=20))
        return _offline_specs[1], False


# ---- short, readable replies -------------------------------------------------------------------

def show(v: Any) -> str:
    if isinstance(v, str):
        return f'"{v}"'
    if isinstance(v, float) and v == int(v) and abs(v) < 1e15:
        return str(int(v))
    return json.dumps(v, ensure_ascii=False)


def choice_text(g: dict) -> str:
    """A ready-made formula and what its inputs a to d mean."""
    asks = ", ".join(f"{k} {a['label'].lower()}{' ' + a['unit'] if a.get('unit') else ''} = {show(a['default'])}" for k, a in (g.get("asks") or {}).items())
    return g["value"] + (f" ({asks})" if asks else "")


def port_text(p: dict, output: bool = False) -> str:
    kind = p["type"]
    access = p.get("access", "item")
    if access in ("list", "grid", "tree"):
        kind = {"list": f"list of {kind}", "grid": f"grid of {kind}", "tree": f"{kind}, any nesting"}[access]
    s = f"{p['name']}: {kind}"
    if output:
        return s + (f" ({p['doc']})" if p.get("doc") else "")
    if p.get("required"):
        s += ", required"
    elif p.get("default") not in (None, ""):
        s += f" = {show(p['default'])}"
    if p.get("gallery"):
        s += " one of " + " | ".join(choice_text(g) for g in p["gallery"])
    elif p.get("options"):
        s += " one of " + "|".join(o for o in map(str, p["options"]) if o)
    lo, hi = p.get("min"), p.get("max")
    if lo is not None or hi is not None:
        s += f" [{'' if lo is None else show(lo)}..{'' if hi is None else show(hi)}]"
    if p.get("wire") is False:
        s += ", typed in only"
    return s + (f" ({p['doc']})" if p.get("doc") else "")


def node_text(n: dict) -> str:
    out = [f"{n['id']} - {n['name']} [{n['category']}] {n['doc']}"]
    if n["inputs"]:
        out.append("  in   " + "\n       ".join(port_text(p) for p in n["inputs"]))
    out.append("  out  " + "\n       ".join(port_text(p, True) for p in n["outputs"]))
    return "\n".join(out)


def shape_text(o: dict) -> str:
    if not o.get("count"):
        return "nothing"
    dims = o.get("shape") or []
    if o.get("depth"):
        size = "x".join(str(d) for d in dims)
        if math.prod(dims) != o["count"] or len(dims) != o["depth"]:
            size += f" uneven, {o['count']} in all"
        return f"{o['type']} {size}"
    text = (o.get("sample") or [""])[0]
    return f"{o['type']} = {text}" if o["type"] in ("number", "text") or len(text) < 40 else o["type"]


def report_text(report: dict, types: dict[str, str] | None = None, outputs: bool = True, parts: list | None = None) -> str:
    """One evaluation, condensed: errors, warnings, parts, then the shape of every other output."""
    types = types or {}
    nodes = report.get("nodes") or {}
    lines = [f"{'OK' if report.get('ok') else 'HAS ERRORS'}: {len(nodes)} nodes, {report.get('ms', 0)} ms"]
    if report.get("error"):
        lines.append(f"ERROR in the recipe: {report['error']}")
    if report.get("draft"):
        out = report["draft"].get("left_out") or []
        lines.append("DRAFT: a light version is shown" + (f", without {', '.join(out)}" if out else "") + '. {"op": "draft", "on": false} brings back full detail')
    waiting = []
    for i, n in nodes.items():
        kind = f" ({types[i]})" if types.get(i) else ""
        if n.get("error", "").startswith("Waiting for"):
            waiting.append(i)
        elif n.get("error"):
            lines.append(f"ERROR {i}{kind}: {n['error']}")
        if n.get("warning"):
            lines.append(f"warning {i}{kind}: {n['warning']}")
    if waiting:
        lines.append("Not reached because of the errors above: " + ", ".join(waiting))
    asked = [i for i, n in nodes.items() if n.get("later") == "click"]
    if asked:
        lines.append("Not worked out until somebody asks, to stay quick: " + ", ".join(asked) + ". inspect_node and save_pack work it out")
    gated = [i for i, n in nodes.items() if n.get("later") == "gate"]
    if gated:
        lines.append("Not worked out because a data_gate is off: " + ", ".join(gated) + ". Files include it")
    slow = sorted(((n["ms"], i) for i, n in nodes.items() if n.get("ms", 0) > 50), reverse=True)[:3]
    if slow:
        lines.append("Slowest: " + ", ".join(f"{i} {ms} ms" for ms, i in slow))
    if parts is not None:
        lines += [f"part {p['name']}{' [' + p['material'] + ']' if p.get('material') else ''}: {p['text']}" for p in parts]
    else:
        lines += [f"part {p['name']}{' [' + p['material'] + ']' if p.get('material') else ''}: {p['pieces']} piece{'s' if p['pieces'] != 1 else ''}"
                  for p in report.get("parts") or []]
    if not report.get("parts") and report.get("ok"):
        lines.append("Nothing is shown yet: add an output node and wire geometry into it.")
    stats = {k: v for k, v in (report.get("stats") or {}).items() if v not in (None, 0)}
    if stats:
        lines.append("in the model: " + ", ".join(f"{k.replace('_', ' ')} {v}" for k, v in stats.items()))
    if outputs:
        shapes = []
        for i, n in nodes.items():
            o = n.get("outputs") or {}
            if any(p.get("type") == "part" for p in o.values()):
                continue
            if o:
                shapes.append(f"{i}: " + "; ".join((f"{k} " if len(o) > 1 else "") + shape_text(v) for k, v in o.items()))
        if len(shapes) > 45:
            shapes = shapes[:45] + [f"... and {len(shapes) - 45} more (use inspect_node)"]
        if shapes:
            lines.append("results:")
            lines += ["  " + s for s in shapes]
    return "\n".join(lines)


def without_files(node: dict) -> dict:
    """Tables, pictures and names of files belong to the user and stay in the component. Sent back as it is, each stays: core/kept.rb."""
    inputs = dict(node.get("inputs") or {})
    data = inputs.get("data")
    if node.get("type") == "table_file":
        wired = isinstance(data, str) and data.startswith("@") or isinstance(data, dict) and "from" in data
        if data and not wired and not (isinstance(data, str) and (data.startswith("(") or not data.strip())):
            rows = data.get("rows") if isinstance(data, dict) else data if isinstance(data, list) else data.splitlines()
            inputs["data"] = f"(kept: a table of {len(rows or [])} rows that is in the component. Its values are not shown)"
        if isinstance(inputs.get("name"), str) and inputs["name"]:
            inputs["name"] = "(kept: the name of the file)"
    image = inputs.get("image")
    if node.get("type") == "picture" and isinstance(image, str) and image and not image.startswith("("):
        inputs["image"] = "(kept: the picture that is in the component)"
    if node.get("type") == "picture" and node.get("label"):
        node = {**node, "label": "(kept: the label of the picture)"}  # often the name of its file
    return {**node, "inputs": inputs} if inputs else node


def recipe_text(graph: dict, tables: bool = False) -> str:
    """JSON with one node per line and no canvas positions. tables: with what is in tables and pictures."""
    clean = (lambda n: n) if tables else without_files
    head = {k: v for k, v in graph.items() if k not in ("nodes", "groups", "cricket")}
    if isinstance(head.get("blocks"), dict):
        head["blocks"] = {k: {**b, "nodes": [clean(n) for n in b["nodes"]]} if isinstance(b, dict) and isinstance(b.get("nodes"), list) else b
                          for k, b in head["blocks"].items()}
    nodes = [json.dumps(clean({k: v for k, v in n.items() if k != "pos"}), ensure_ascii=False) for n in graph.get("nodes", [])]
    text = json.dumps(head, ensure_ascii=False)[:-1] + (", " if head else "") + '"nodes": [\n  ' + ",\n  ".join(nodes) + "\n]"
    if graph.get("groups"):
        text += ', "groups": ' + json.dumps(graph["groups"], ensure_ascii=False)
    return text + "}"


def as_recipe(recipe: Any) -> dict:
    if isinstance(recipe, str):
        text = re.sub(r"\A\s*```\w*\s*|\s*```\s*\Z", "", recipe)
        try:
            recipe = json.loads(text)
        except ValueError as e:
            raise ToolError(f"The recipe is not valid JSON: {e}") from None
    if isinstance(recipe, list):
        recipe = {"nodes": recipe}
    if not isinstance(recipe, dict) or not isinstance(recipe.get("nodes"), list):
        raise ToolError('A recipe is an object with a "nodes" list, such as {"name": "Box", "nodes": [...]}')
    return recipe


def types_of(graph: dict | None) -> dict[str, str]:
    return {str(n.get("id")): str(n.get("type")) for n in (graph or {}).get("nodes", []) if isinstance(n, dict)}


def built(verb: str, r: dict, graph: dict | None = None) -> str:
    text = f'{verb} "{r.get("name", "")}", ref {r["ref"]}\n' if r.get("name") else f"{verb} ref {r['ref']}\n"
    rep = r.get("report") or {}
    text += report_text(rep, types_of(graph))
    if rep and not rep.get("ok"):
        text += "\nThe component is in the model. Repair it with edit_recipe rather than creating another."
    return text


def picture(recipe: dict, view: str, size: str = "1200x800") -> Image:
    try:
        import numpy  # noqa: F401
        import PIL  # noqa: F401
    except ImportError:
        raise ToolError("The offline picture needs the Python packages numpy and pillow. Use screenshot with SketchUp open instead.") from None
    with tempfile.TemporaryDirectory(prefix="cricket") as d:
        scene, png = os.path.join(d, "scene.bin"), os.path.join(d, "out.png")
        engine("check", {"graph": recipe, "scene": scene})
        p = subprocess.run([sys.executable, str(ROOT / "tools" / "render.py"), scene, png, f"--view={view}", "--size", size],
                           capture_output=True, stdin=subprocess.DEVNULL, timeout=BUILD_TIMEOUT,
                           creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        if p.returncode or not os.path.exists(png):
            raise ToolError("The picture could not be drawn: " + p.stderr.decode("utf-8", "replace").strip()[-300:])
        return Image(data=Path(png).read_bytes(), format="png")


# ---- finding nodes -----------------------------------------------------------------------------

# What people (and Grasshopper users) call things, in the words the nodes use.
ALIASES = {
    "array": "series grid copies place", "extrude": "extrusion", "pull": "extrude", "attractor": "distance closest remap",
    "random": "jitter seed", "facade": "panels surface", "lattice": "grid frame pipe", "tube": "pipe", "sweep": "pipe",
    "louvre": "slat", "louver": "slat", "fins": "slat", "interpolate": "curve smooth", "nurbs": "curve smooth",
    "graft": "nest group", "flatten": "list join", "cull": "filter", "dispatch": "split filter", "evaluate": "point at",
    "boolean": "subtract union", "terrain": "noise surface", "bend": "twist deform", "copy": "place move", "orient": "place",
    "repeat": "series copies", "mapper": "curve_map", "expression": "formula", "math": "formula", "number": "slider series",
    "round": "circle cylinder", "hole": "holes perforate", "cells": "voronoi", "waffle": "slices", "contour": "slices",
}


def words(text: str) -> list[str]:
    out = []
    for w in re.findall(r"[a-z0-9]+", text.lower()):
        out.append(w[:-1] if len(w) > 3 and w.endswith("s") and not w.endswith("ss") else w)
    return out


def score(n: dict, query: list[str], phrase: str) -> float:
    ident = " ".join(words(n["id"].replace("_", " ")))
    name = " ".join(words(n["name"]))
    if phrase and phrase in (ident, name):
        return 100.0
    title = set(ident.split()) | set(name.split())
    keys = set(words(" ".join(n.get("keywords") or [])))
    doc = set(words(n["doc"]))
    ports = set(words(" ".join(p["name"] + " " + p["type"] + " " + " ".join(map(str, p.get("options") or []))
                                for p in n["inputs"] + n["outputs"])))
    cat = set(words(n["category"]))
    total = 0.0
    for w in query:
        if w in title:
            s = 10.0
        elif w in keys:
            s = 7.0
        elif any(t.startswith(w) or (len(t) > 3 and w.startswith(t)) for t in title if len(w) > 2):
            s = 6.0
        elif w in cat:
            s = 3.5
        elif w in doc:
            s = 3.0
        elif w in ports:
            s = 2.0
        elif len(w) > 3 and any(t.startswith(w[:4]) for t in keys | doc):
            s = 1.0
        else:
            s = 0.0
        total += s
    if len(query) > 1 and phrase and phrase in f"{ident} {name}":
        total += 8
    # The description using the same turn of phrase counts too: "along a curve".
    said, told = phrase.split(), f" {' '.join(words(n['doc']))} "
    if any(f" {' '.join(said[i:i + 3])} " in told for i in range(len(said) - 2)):
        total += 7
    return total / len(query) ** 0.5 if query else 0.0


STOP = {"a", "an", "the", "of", "to", "in", "on", "for", "with", "and", "or", "along", "by", "make", "create", "from", "into", "node", "get"}


def rank(specs: list[dict], query: str, limit: int) -> list[dict]:
    q = [w for w in words(query) if w not in STOP] or words(query)
    phrase = " ".join(words(query))
    scored = {n["id"]: score(n, q, phrase) for n in specs}
    extra = [a for w in q for a in words(ALIASES.get(w, ""))]
    for n in specs:
        if extra:
            scored[n["id"]] += 0.35 * max(score(n, [a], "") for a in extra)
    best = max(scored.values(), default=0)
    hits = [n for n in specs if scored[n["id"]] >= max(2.0, min(best, 15) * 0.22)]
    return sorted(hits, key=lambda n: -scored[n["id"]])[:limit]


# ---- the tools ---------------------------------------------------------------------------------

mcp = MCPServer("cricket", title="Cricket for SketchUp", instructions=INSTRUCTIONS, log_level="WARNING")

Recipe = Annotated[dict[str, Any] | str, Field(description='The recipe as a JSON object: {"name": ..., "nodes": [{"id", "type", "inputs", ...}]}')]
Ref = Annotated[str | None, Field(description="Component ref or name. Leave out for the selected or most recently used one")]
Position = Annotated[list[float] | None, Field(description="[x, y, z] in millimetres. Leave out to place it beside what is already there",
                                               min_length=3, max_length=3)]
Values = Annotated[dict[str, Any], Field(description='{node id: new value}, such as {"height": 3200}. For another input than value: '
                                                     '{"node": {"input": value}}')]
View = Annotated[str, Field(description='iso, front, back, left, right, top')]


def tool(fn):
    """Registers a tool whose reply is plain text or a picture, with friendly errors."""
    import functools

    @functools.wraps(fn)
    def run(*a, **k):
        try:
            return fn(*a, **k)
        except NoSketchUp as e:
            raise ToolError(str(e)) from None
    mcp.add_tool(run, structured_output=False)
    return fn


@tool
def status(
    model: Annotated[str | None, Field(description="With several SketchUp windows open: the name of the model to work in from now on")] = None,
) -> str:
    """Is SketchUp connected, and what is in the open model? Lists the Cricket components with their refs. Call this first.
    When several SketchUp windows are open it names them: make sure you work in the one the user means."""
    if model:
        bridge.use(model)
    try:
        s = bridge.call("status", timeout=10)
    except NoSketchUp as e:
        ready = shutil.which("ruby") and (ROOT / "mcp" / "offline.rb").exists()
        return f"{e}\n" + ("Meanwhile find_nodes, describe_nodes, check_recipe and get_example work without SketchUp." if ready else
                           "Checking recipes without SketchUp needs Ruby, which was not found.")
    text = f"Connected to SketchUp {s.get('sketchup')} with Cricket {s.get('version')}. Model: {s.get('model')}."
    others = [w for w in bridge.windows() if not w["current"]]
    if others:
        text += (" OTHER WINDOWS ARE OPEN: " + ", ".join(f"'{w['model']}' ({w['entry']['port']})" for w in others)
                 + ". If the user means one of those, call status with model set to its name before changing anything.")
    return text + ("\n" + list_components() if s.get("components") else " No Cricket components yet.")


@tool
def find_nodes(
    query: Annotated[str, Field(description="What you want to do, in a few words: 'points along a curve', 'loft', 'hexagon panels'")] = "",
    category: Annotated[str, Field(description="Controls, Maths, Lists, Vectors, Curves, Surfaces, Solids, Meshes, Fields, Transform, Patterns, Growth, Folding, Terrain, Making, Structure, Analysis, Finish or My nodes")] = "",
    limit: Annotated[int, Field(ge=1, le=40)] = 8,
) -> str:
    """Search the node types you can use in a recipe. Returns the best matches first, each with every input (type, default,
    options) and output, which is all you need to use it. With no query, lists the ids of every node by category."""
    specs, live = node_specs()
    if category:
        cats = {n["category"].lower(): n["category"] for n in specs}
        c = cats.get(category.strip().lower())
        if not c:
            raise ToolError(f"There is no category '{category}'. Use one of: {', '.join(dict.fromkeys(cats.values()))}")
        specs = [n for n in specs if n["category"] == c]
    if not query.strip():
        if category:
            return "\n".join(f"{n['id']} - {n['doc']}" for n in specs) + "\n\nUse describe_nodes for inputs and outputs."
        groups: dict[str, list[str]] = {}
        for n in specs:
            groups.setdefault(n["category"], []).append(n["id"])
        return "\n".join(f"{c}: {', '.join(ids)}" for c, ids in groups.items()) + "\n\nUse describe_nodes for inputs and outputs."
    hits = rank(specs, query, limit)
    if not hits:
        return f"Nothing matches '{query}'. Try one or two plain words, or call find_nodes with no query to list every node."
    return "\n".join(node_text(n) for n in hits) + ("" if live else f"\n{OFFLINE_NOTE}")


@tool
def describe_nodes(ids: Annotated[list[str], Field(description='Node type ids, such as ["slider", "output"]', min_length=1)]) -> str:
    """Full inputs and outputs of node types whose ids you already know."""
    specs, live = node_specs()
    by = {n["id"]: n for n in specs}
    out = []
    for i in ids:
        if i in by:
            out.append(node_text(by[i]))
        else:
            near = [n["id"] for n in rank(specs, i.replace("_", " "), 4)]
            out.append(f"{i} - there is no such node." + (f" Close: {', '.join(near)}" if near else ""))
    return "\n".join(out) + ("" if live else f"\n{OFFLINE_NOTE}")


@tool
def check_recipe(
    recipe: Recipe,
    picture_view: Annotated[str | None, Field(description="Also draw it from here: iso, front, back, left, right, top or 'az,el' degrees. "
                                                          "Drawn without SketchUp")] = None,
) -> Any:
    """Run a recipe without building anything. Reports errors, warnings, the parts it would make and the shape of every result,
    such as "pts: point 6x12" (6 lists of 12). Do this before create_component; it is fast and leaves the model alone."""
    g = as_recipe(recipe)
    live = True
    try:
        r = bridge.call("check", {"graph": g})
    except NoSketchUp:
        live = False
        r = engine("check", {"graph": g})
    text = report_text(r["report"], types_of(g), parts=r.get("parts"))
    told = {n.get("error") for n in (r["report"].get("nodes") or {}).values()} | {r["report"].get("error")}
    more = [p for p in r.get("problems") or [] if p.get("message") not in told]
    if more:
        text += "\n" + "\n".join(f"problem {p.get('node') or 'recipe'}: {p['message']}" for p in more)
    if r.get("size"):
        text += f"\noverall size: {r['size']}"
    if not live:
        text += f"\n{OFFLINE_NOTE}"
    if picture_view and r["report"].get("parts"):
        return [text, picture(g, picture_view)]
    return text


@tool
def create_component(
    recipe: Recipe,
    name: Annotated[str | None, Field(description="Component name; the recipe's name if left out")] = None,
    position: Position = None,
) -> str:
    """Build a recipe as a new component in the SketchUp model. Returns its ref and a report. To change it afterwards use
    edit_recipe or set_values with that ref; do not create it again."""
    g = as_recipe(recipe)
    return built("Created", bridge.call("create", {"graph": g, "name": name, "position": position}), g)


@tool
def get_recipe(ref: Ref = None, tables: Annotated[bool, Field(description="Also show what is in tables and pictures. Only when the user asks you to read them")] = False) -> str:
    """The full recipe of a component as JSON, with the values it has now. Read it before editing something you did not just write.
    Tables and pictures from the user's files are left out; they stay in the component."""
    r = bridge.call("get", {"ref": ref})
    return f'"{r.get("name")}", ref {r["ref"]}\n{recipe_text(r["graph"], tables)}'


@tool
def edit_recipe(
    edits: Annotated[list[dict[str, Any]] | None, Field(description="Edits, applied in order. See the tool description")] = None,
    ref: Ref = None,
    recipe: Annotated[dict[str, Any] | str | None, Field(description="Instead of edits: a whole new recipe for this component")] = None,
) -> str:
    """Change the recipe of a component in place. All or nothing: if one edit is wrong, nothing changes.
    Edits:
      {"op": "set", "id": "a", "inputs": {"count": 12, "curve": "@rail.curve", "old": null}, "label": "..", "publish": true}
      {"op": "set", "id": "cover", "show_when": {"node": "roof", "is": true}}   shows a control or save button in Entity Info only while it
        matters. "node" is a toggle, choice or slider; use one of "is", "is_not" (a value or a list), "above", "below". It keeps its value
        while hidden, and null shows it always. In a new recipe, write show_when on the node itself, beside publish
      {"op": "set", "id": "width", "number_box": true}   Entity Info shows this slider as a box to type an exact value in (false: a slider
        again). Good for sizes someone will build; keep sliders for trying things out. Also written beside publish in a new recipe
      {"op": "set", "id": "width", "handle": true}   lets a person drag this slider in the model itself, after pressing Handles in the model in
        Entity Info. Cricket finds the place. null takes it away. Only when they ask for it, or for one to four main sizes
      {"op": "add", "node": {"id": "b", "type": "move", "inputs": {...}}}
      {"op": "remove", "id": "a"}      {"op": "rename", "id": "a", "new_id": "b"}
      {"op": "connect", "from": "a.points", "to": "b.points", "append": true}      {"op": "disconnect", "to": "b.points"}
      {"op": "expose", "id": "a", "input": "width", "label": "Shelf width", "min": 100, "max": 900, "step": 10, "unit": "mm"}
        gives a person a control in Entity Info for any input of any node: a slider, checkbox, choice, colour, three sliders for a
        point, or lines they draw. The value stays as it is. Everything after input is optional.
      {"op": "picture", "id": "photo", "file": "C:/.../face.jpg"}   puts a small copy of a picture file into a node of type picture
      {"op": "table", "id": "list", "file": "C:/.../parts.xlsx"}   puts a copy of an Excel or CSV table into a node of type table_file
      {"op": "save_state", "name": "Tall"}   saves the published controls under a name; people switch between them in Entity Info
      {"op": "load_state", "name": "Tall"}   {"op": "remove_state", "name": "Tall"}
      {"op": "make_node", "ids": ["a", "b"], "name": "Bolt"}   packs nodes into one node of type my:bolt, usable many times. Sliders inside
        become inputs. The same name again replaces the definition everywhere. {"op": "unpack", "id": "bolt"} opens it up again;
        {"op": "save_node", "id": "bolt"} keeps it in My nodes for every recipe, over an older one of that name: ask the user first
        A node of type loop runs such a node many times on its own results: {"node": "Bolt", "times": 20, "a": "@start"}
      {"op": "write_node", "name": "Zigzag", "code": "(0...n).map { |i| pt(i * 10, i.odd? ? 50 : 0) }", "inputs": [{"name": "n", "type": "int",
        "default": 5}], "outputs": [{"name": "points", "type": "point", "access": "list"}], "values": {"n": "@count"}}   a node written in Ruby.
        Inputs are variables; the last line is the result, or {name: value} for several outputs. Use pt(x, y, z), polyline(points, closed:,
        smooth:), node('box', width: 5) for any node, warn('text'). "id" rewrites an existing script. It does not run until the user opens it on
        the canvas, reads it and presses Allow: say in plain words what it does and ask for that. Never look for a way around it.
      {"op": "set", "id": "a", "lists": {"in.points": ["flatten"], "out.mesh": ["graft"]}}   changes the list at a port without a node: reverse,
        simplify, flatten or graft (each item in its own list). It replaces all switches of that node; null takes them off
      {"op": "set", "id": "a", "off": true}   switches a node off: it passes on what it gets. "quiet": true hides its wires on the canvas
      {"op": "draft", "on": true}   a light version of a heavy recipe; "draft": "keep" or "skip" in set decides for one output
      {"op": "recipe", "name": "..", "doc": ".."}
    set only touches the inputs you name; null returns an input to its default."""
    if recipe is not None:
        if edits:
            raise ToolError("Give either edits or a whole recipe, not both")
        g = as_recipe(recipe)
        return built("Replaced the recipe of", bridge.call("replace", {"ref": ref, "graph": g}), g)
    if not edits:
        raise ToolError("Give a list of edits, or a whole recipe")
    r = bridge.call("edit", {"ref": ref, "ops": edits})
    return built("Edited", {**r, "name": (r.get("graph") or {}).get("name")}, r.get("graph"))


@tool
def set_values(values: Values, ref: Ref = None) -> str:
    """Change control values of a component (sliders, toggles, choices, colours) and rebuild it. Quicker than edit_recipe."""
    r = bridge.call("set", {"ref": ref, "values": values})
    rep = r.get("report") or {}
    return f"Set {', '.join(f'{k} = {show(v)}' for k, v in values.items())} on ref {r['ref']}\n" + report_text(rep, outputs=False)


@tool
def inspect_node(
    node: Annotated[str, Field(description="Node id inside the recipe")],
    port: Annotated[str | None, Field(description="One output; all of them if left out")] = None,
    limit: Annotated[int, Field(ge=1, le=500, description="How many values to show per output")] = 20,
    ref: Ref = None,
) -> str:
    """The actual values a node gives, to find out why something looks wrong."""
    r = bridge.call("inspect", {"ref": ref, "node": node, "port": port, "limit": limit})
    out = []
    for k, o in (r.get("outputs") or {}).items():
        vals = o.get("values") or []
        size = f" {'x'.join(map(str, o['shape']))}" if o.get("depth") else ""
        out.append(f"{r['node']}.{k}: {o.get('type') or 'nothing'}{size}, {o.get('count')} in all\n  " + "\n  ".join(vals)
                   + (f"\n  ... {o['count'] - len(vals)} more" if o.get("count", 0) > len(vals) else ""))
    return "\n".join(out)


@tool
def make_variant(
    values: Annotated[dict[str, Any] | None, Field(description="Control values that differ from the original: {node id: value}")] = None,
    ref: Ref = None,
    position: Position = None,
    name: str | None = None,
    state: Annotated[str | None, Field(description="Start from these saved settings; values are applied after them")] = None,
) -> str:
    """Copy a component as a separate one with its own values, leaving the original alone. Use it to compare options side by side."""
    return built("Made variant", bridge.call("variant", {"ref": ref, "values": values or {}, "position": position, "name": name, "state": state}))


@tool
def search_settings(
    seconds: Annotated[float, Field(description="How long to look, up to 120", gt=0, le=120)] = 20,
    goal: Annotated[str | None, Field(description="Id of the goal node. Needed only when there are several")] = None,
    controls: Annotated[list[str] | None, Field(description="Ids of the published controls it may change. Leave out for all that matter")] = None,
    ref: Ref = None,
) -> str:
    """Look for the slider values that suit the recipe's goal node best. Changes nothing: apply a design with set_values."""
    p = {"ref": ref, "seconds": seconds} | ({"goal": goal} if goal else {}) | ({"controls": controls} if controls else {})
    r = bridge.call("search", p)
    stop = time.monotonic() + seconds + 60
    while not r["done"] and time.monotonic() < stop:
        r = bridge.call("search", {"do": "more"})

    def show(d: dict | None) -> str:
        return "nothing yet" if not d or d["value"] is None else f"{d['value']:g}" + ("" if d["allowed"] else " (breaks a limit)")

    lines = [f"Tried {r['tries']} of {r['combinations']} designs. Now: {show(r.get('now'))}. Best: {show(r.get('best'))}"]
    names = r.get("controls") or {}
    for d in r.get("designs") or []:
        lines.append(f"{show(d)}: " + json.dumps(d["values"], ensure_ascii=False))
    if not r.get("designs"):
        lines.append("Nothing better than the present settings was found")
    if names:
        lines.append("Changed: " + ", ".join(f"{k} = {v}" for k, v in names.items()))
    if r.get("left_out"):
        lines.append("Not changed: " + "; ".join(r["left_out"]))
    if r.get("trouble"):
        lines.append(f"{r['failed']} designs failed, mostly: {r['trouble']}")
    return "\n".join(lines)


@tool
def bake_component(
    ref: Ref = None,
    replace: Annotated[bool, Field(description="True: the component itself becomes plain and loses its recipe. Only when the user asks for that")] = False,
) -> str:
    """Make ordinary SketchUp geometry out of a component, with no recipe behind it. Normally as a copy beside the live one, which stays."""
    r = bridge.call("bake", {"ref": ref, "replace": replace})
    return f"Baked '{r['name']}'" + (": it is plain geometry now. Undo in SketchUp brings the recipe back" if r["replaced"] else " as a plain copy beside it")


@tool
def save_cut_file(
    file: Annotated[str, Field(description="Full path of the new file, ending in .dxf or .svg")],
    node: Annotated[str | None, Field(description="Id of the cut_file node. Needed only when there are several")] = None,
    ref: Ref = None,
    replace: Annotated[bool, Field(description="Overwrite the file if it exists. Only when the user asked for that")] = False,
) -> str:
    """Save the parts of a cut_file node as DXF or SVG for a laser cutter or router, with true circles and arcs. Units are mm."""
    path = Path(file).expanduser()
    kind = path.suffix.lower()
    if kind not in (".dxf", ".svg"):
        raise ToolError("The file name must end in .dxf or .svg")
    if not path.is_absolute() or not path.parent.is_dir():
        raise ToolError(f"Give a full path in a folder that exists. '{path.parent}' does not")
    if path.exists() and not replace:
        raise ToolError(f"{path} exists already. Choose another name, or pass replace=true if the user wants it overwritten")
    r = bridge.call("cut_file", {"ref": ref, "node": node, "kind": kind[1:]})
    path.write_bytes(r["text"].encode("utf-8"))
    return f"Saved {path}\n{r['report']}\nLayers: CUT (red), ENGRAVE (blue), SHEET (grey, not for cutting)."


@tool
def save_pack(
    folder: Annotated[str, Field(description="Full path of an existing folder. A new folder is made inside it")],
    node: Annotated[str | None, Field(description="Id of the export node. Needed only when there are several")] = None,
    ref: Ref = None,
) -> str:
    """Save everything an export node makes: DXF, SVG, saw list, STL, 3MF, STEP, BTLx, stickers, parts list, and drawings in LayOut and PDF. It always goes
    into a new folder, so nothing is overwritten. Drawings can take a minute, and SketchUp does not respond meanwhile.
    Round and curved parts are worked out again in smaller steps for STL, 3MF and STEP unless the node's input finer is off, so the model can stay light."""
    path = Path(folder).expanduser()
    if not path.is_absolute() or not path.is_dir():
        raise ToolError(f"Give the full path of a folder that exists. '{path}' does not")
    r = bridge.call("save_pack", {"ref": ref, "node": node, "folder": str(path)})
    notes = "\nTell the user:\n" + "\n".join(f"- {n}" for n in r["notes"]) if r.get("notes") else ""
    return f"Saved in {r['folder']}:\n" + "\n".join(f"- {f}" for f in r["files"]) + notes


@tool
def list_components() -> str:
    """The Cricket components in the open model: ref, name, and published controls with their values and ranges."""
    items = bridge.call("components", timeout=15)
    if not items:
        return "No Cricket components in this model."
    out = []
    for c in items:
        copies = f", {c['copies']} copies" if c.get("copies", 1) != 1 else ""
        recipe = f" (recipe {c['recipe']})" if c.get("recipe") and c["recipe"] != c["name"] else ""
        out.append(f"{c['ref']} \"{c['name']}\"{recipe}, {c.get('nodes', '?')} nodes{copies}{' - ACTIVE' if c.get('active') else ''}")
        for k in c.get("controls") or []:
            span = f" [{show(k['min'])}..{show(k['max'])}]" if k.get("min") is not None and k.get("max") is not None else ""
            span += f" one of {'|'.join(map(str, k['options']))}" if k.get("options") else ""
            label = f" \"{k['label']}\"" if k.get("label") else ""
            when = f", shown only when {k['shown_when']}{' (hidden now)' if k.get('hidden') else ''}" if k.get("shown_when") else ""
            out.append(f"    {k['id']}{label} = {show(k.get('value'))}{span}{when}")
        if c.get("error"):
            out.append(f"    cannot be opened: {c['error']}")
        if c.get("draft"):
            out.append("    draft is on: a light version is shown")
        if c.get("states"):
            out.append("    saved settings: " + ", ".join(f"{s} (in use)" if s == c.get("state") else s for s in c["states"]))
    return "\n".join(out)


def example_files() -> dict[str, Path]:
    return {f.stem: f for f in sorted((ROOT / "cricket" / "examples").glob("*.json"))}


@tool
def list_examples() -> str:
    """Ready-made recipes that work. Reading one close to your goal with get_example is the quickest way to learn good patterns."""
    out = []
    for i, f in example_files().items():
        try:
            h = json.loads(f.read_text("utf-8"))
        except ValueError:
            continue
        out.append(f"{i} - {h.get('name')}: {h.get('doc') or ''}".rstrip(": "))
    if not out:
        out = [f"{e['id']} - {e['name']}: {e.get('doc') or ''}".rstrip(": ") for e in bridge.call("examples", timeout=15)]
    return "\n".join(out) or "There are no examples installed."


@tool
def get_example(id: Annotated[str, Field(description="Example id from list_examples")]) -> str:
    """The full recipe of an example, to learn from or adapt. Works without SketchUp."""
    files = example_files()
    if id not in files:
        raise ToolError(f"There is no example '{id}'. There are: {', '.join(files) or 'none'}")
    return recipe_text(json.loads(files[id].read_text("utf-8")), tables=True)


@tool
def place_example(id: Annotated[str, Field(description="Example id from list_examples")], position: Position = None) -> str:
    """Build an example in the model as a new component."""
    return built("Placed", bridge.call("example", {"id": id, "position": position}))


@tool
def screenshot(
    ref: Ref = None,
    view: Annotated[Literal["iso", "front", "back", "left", "right", "top", "current"], Field(
        description="current keeps the user's camera")] = "iso",
    width: Annotated[int, Field(ge=200, le=2400)] = 1200,
    height: Annotated[int, Field(ge=200, le=2400)] = 800,
) -> Image:
    """A picture of the SketchUp view, zoomed to one component if you give a ref, otherwise to the whole model. Always look at
    what you built. Every view except current moves the user's camera."""
    r = bridge.call("screenshot", {"ref": ref, "view": view, "width": width, "height": height})
    return Image(data=base64.b64decode(r["png"]), format="png")


@tool
def remove_component(ref: Annotated[str, Field(description="Component ref or name, from list_components")]) -> str:
    """Delete a Cricket component from the model, with every copy of it. The user can undo it in SketchUp."""
    bridge.call("remove", {"ref": ref})
    return f"Removed {ref}."


@tool
def open_editor(ref: Ref = None) -> str:
    """Show the recipe of a component on the Cricket canvas in SketchUp, so the user can see and change the nodes."""
    bridge.call("open_editor", {"ref": ref})
    return "The Cricket canvas is open in SketchUp."


def refuse_unknown_arguments():
    """A misspelt argument must fail: dropped silently, an edit meant for one component lands on another."""
    for tool in mcp._tool_manager.list_tools():
        model = tool.fn_metadata.arg_model
        model.model_config["extra"] = "forbid"
        model.model_rebuild(force=True)
        tool.parameters["additionalProperties"] = False


refuse_unknown_arguments()

if __name__ == "__main__":
    mcp.run()
