"""Runs mcp/cricket_mcp.py as a real MCP server over stdio, against a fake SketchUp bridge and
without one.    python test/mcp_test.py"""
import asyncio
import base64
import json
import os
import re
import shutil
import socket
import socketserver
import sys
import tempfile
import threading
import time
import traceback
import unittest
from pathlib import Path

from mcp import Client, StdioServerParameters

ROOT = Path(__file__).resolve().parent.parent
SERVER = ROOT / "mcp" / "cricket_mcp.py"
PNG = base64.b64encode(b"\x89PNG\r\n\x1a\nfake").decode()
RUBY = shutil.which("ruby")

NODES = [
    {"id": "slider", "name": "Number slider", "category": "Controls", "doc": "A number you can drag.", "keywords": ["number"], "control": True,
     "inputs": [{"name": "value", "type": "number", "label": "Value", "default": 10, "wire": False}],
     "outputs": [{"name": "value", "type": "number", "label": "Value"}]},
    {"id": "divide_curve", "name": "Divide curve", "category": "Curves", "doc": "Places points evenly along a curve.", "keywords": ["points", "split"],
     "inputs": [{"name": "curve", "type": "curve", "label": "Curve", "required": True},
                {"name": "count", "type": "int", "label": "Count", "default": 10, "min": 1, "doc": "Number of gaps"}],
     "outputs": [{"name": "points", "type": "point", "access": "list", "label": "Points"}]},
    {"id": "output", "name": "Output", "category": "Finish", "doc": "Sends geometry to SketchUp.", "keywords": ["bake"],
     "inputs": [{"name": "geometry", "type": "geometry", "access": "tree", "label": "Geometry", "required": True}],
     "outputs": [{"name": "part", "type": "any", "label": "Part"}]},
]
GRAPH = {"cricket": 1, "name": "Rail", "nodes": [
    {"id": "n", "type": "slider", "publish": True, "inputs": {"value": 11}, "pos": [0, 0]},
    {"id": "pts", "type": "divide_curve", "inputs": {"count": {"from": "n"}}, "pos": [260, 0]},
    {"id": "out", "type": "output", "inputs": {"geometry": {"from": "pts.points"}}, "pos": [520, 0]}]}
GOOD = {"ok": True, "ms": 3.2, "computed": 3, "error": None, "nodes": {
    "n": {"ms": 0, "outputs": {"value": {"type": "number", "depth": 0, "count": 1, "shape": [], "sample": ["11"]}}},
    "pts": {"ms": 1, "warning": "Short curve", "outputs": {"points": {"type": "point", "depth": 2, "count": 72, "shape": [6, 12], "sample": ["(0, 0, 0)"]}}},
    "out": {"ms": 0, "outputs": {"part": {"type": "part", "depth": 1, "count": 72, "shape": [72], "sample": []}}}},
    "parts": [{"name": "Posts", "material": "#ff0000", "tag": None, "pieces": 72}], "stats": {"faces": 432, "copies": 72}}
BAD = {"ok": False, "ms": 1, "computed": 1, "error": None, "nodes": {
    "n": {"ms": 0, "outputs": {"value": {"type": "number", "depth": 0, "count": 1, "shape": [], "sample": ["11"]}}},
    "pts": {"ms": 0, "error": "curve needs a value or a wire"}, "out": {"ms": 0, "error": "Waiting for 'pts'"}}, "parts": [], "stats": {}}


class FakeSketchUp:
    """Speaks the bridge protocol and remembers what it was asked."""

    def __init__(self, folder, token="secret", started=None, registered=None, silent=False, name="Model"):
        self.calls, self.token, self.silent, self.name, self.die_on = [], token, silent, name, None
        outer = self

        class Handler(socketserver.StreamRequestHandler):
            def handle(self):
                for line in self.rfile:
                    if outer.silent:
                        time.sleep(6)
                        return
                    req = json.loads(line)
                    if req.get("token") != outer.token:
                        reply = {"id": req["id"], "ok": False, "error": "Wrong token"}
                    elif req["method"] == outer.die_on:
                        outer.stop()
                        return
                    else:
                        outer.calls.append((req["method"], req["params"]))
                        try:
                            reply = {"id": req["id"], "ok": True, "result": outer.answer(req["method"], req["params"])}
                        except ValueError as e:
                            reply = {"id": req["id"], "ok": False, "error": str(e)}
                    self.wfile.write((json.dumps(reply) + "\n").encode())

        class Server(socketserver.ThreadingTCPServer):
            daemon_threads = True

        self.server = Server(("127.0.0.1", 0), Handler)
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, args=(0.05,), daemon=True).start()
        self.file = register(folder, self.port, os.getpid(), registered or token, started or time.time())

    def stop(self):
        threading.Thread(target=self.server.shutdown).start()
        self.server.server_close()

    def answer(self, method, p):
        if p.get("ref") == "nope":
            raise ValueError("There is no Cricket component 'nope' in this model")
        full = {"ref": "42", "name": "Rail", "report": GOOD}
        return {
            "status": lambda: {"version": "0.1.0", "sketchup": "27.0", "model": self.name, "components": 1, "active": "42"},
            "nodes": lambda: NODES,
            "components": lambda: [{"ref": "42", "name": "Rail", "recipe": "Rail", "nodes": 3, "copies": 2, "active": True, "controls": [
                {"id": "cover", "label": "Roof cover", "type": "slider", "value": 40, "min": 0, "max": 100, "shown_when": "Roof is on", "hidden": True},
                {"id": "n", "label": "Posts", "type": "slider", "value": 11, "min": 2, "max": 40},
                {"id": "c", "label": None, "type": "choice", "value": "A", "options": ["A", "B"]}]}],
            "create": lambda: {**full, "report": BAD if p["graph"].get("name") == "Broken" else GOOD},
            "get": lambda: {"ref": "42", "name": "Rail", "graph": GRAPH},
            "edit": lambda: {"ref": "42", "graph": GRAPH, "report": GOOD},
            "replace": lambda: {"ref": "42", "report": GOOD},
            "check": lambda: {"problems": [], "report": GOOD},
            "set": lambda: {"ref": "42", "report": GOOD},
            "inspect": lambda: {"node": p["node"], "outputs": {"points": {"type": "point", "depth": 1, "count": 12, "shape": [12], "values": ["(0, 0, 0)", "(1, 0, 0)"]}}},
            "variant": lambda: {**full, "ref": "43"},
            "cut_file": lambda: {"node": "file", "text": "0\r\nEOF\r\n", "report": "1 cutting line"},
            "screenshot": lambda: {"png": PNG},
            "examples": lambda: [{"id": "stair", "name": "Stair", "doc": "A stair"}],
            "example": lambda: full, "remove": lambda: {"removed": True}, "open_editor": lambda: {"opened": True},
        }[method]()


def register(folder, port, pid, token, started):
    d = Path(folder) / "cricket" / "bridges"
    d.mkdir(parents=True, exist_ok=True)
    f = d / f"{port}.json"
    f.write_text(json.dumps({"port": port, "pid": pid, "token": token, "started": started, "version": "0.1.0"}))
    return f


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Session:
    """An MCP client joined to a freshly started server."""

    def __init__(self, folder, **env):
        self.client = Client(StdioServerParameters(command=sys.executable, args=[str(SERVER)], env={**os.environ, "LOCALAPPDATA": str(folder), "CRICKET_PROBE_TIMEOUT": "2.5", **env}))

    async def __aenter__(self):
        await self.client.__aenter__()
        return self

    async def __aexit__(self, *a):
        return await self.client.__aexit__(*a)

    async def raw(self, name, /, **args):
        return await self.client.call_tool(name, args)

    async def ok(self, name, /, **args):
        r = await self.raw(name, **args)
        text = "\n".join(c.text for c in r.content if c.type == "text")
        assert not r.is_error, f"{name} failed: {text}"
        return text

    async def fail(self, name, /, **args):
        r = await self.raw(name, **args)
        assert r.is_error, f"{name} should have failed: {r.content}"
        text = r.content[0].text
        assert "Traceback" not in text, text
        return text


class McpTest(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="cricket_test")
        self.addCleanup(shutil.rmtree, self.dir, True)

    async def test_scenarios(self):
        """Each one has its own server process and folder. They run side by side to save time."""
        asyncio.get_running_loop().set_debug(False)

        async def run(name):
            case = type(self)("test_scenarios")
            case.setUp()
            try:
                await getattr(case, name)()
            except unittest.SkipTest:
                pass
            except BaseException as e:
                return "".join(traceback.format_exception(e))
            finally:
                await asyncio.to_thread(case.doCleanups)

        names = [n for n in dir(self) if n.startswith("scenario_")]
        for name, problem in zip(names, await asyncio.gather(*map(run, names))):
            with self.subTest(name):
                self.assertIsNone(problem, problem)

    def sketchup(self, **o):
        s = FakeSketchUp(self.dir, **o)
        self.addCleanup(s.stop)
        return s

    def assertHas(self, text, *parts):
        for p in parts:
            self.assertIn(p, text)

    async def scenario_every_tool_with_sketchup(self):
        su = self.sketchup()
        async with Session(self.dir) as s:
            tools = (await s.client.list_tools()).tools
            names = {t.name for t in tools}
            self.assertEqual(names, {
                "status", "find_nodes", "describe_nodes", "check_recipe", "create_component", "get_recipe", "edit_recipe", "set_values",
                "inspect_node", "make_variant", "list_components", "list_examples", "get_example", "place_example", "screenshot",
                "remove_component", "open_editor", "save_cut_file", "save_pack", "bake_component", "search_settings"})
            for t in tools:
                self.assertGreater(len(t.description), 40, t.name)

            self.assertHas(await s.ok("status"), "27.0", "Model: Model", '42 "Rail"', "2 copies", "ACTIVE", 'n "Posts" = 11 [2..40]', "one of A|B")
            t = await s.ok("find_nodes", query="points along a curve")
            self.assertTrue(t.startswith("divide_curve"), t)
            self.assertHas(t, "curve: curve, required", "count: int = 10 [1..] (Number of gaps)", "points: list of point")
            self.assertHas(await s.ok("find_nodes"), "Curves: divide_curve", "Finish: output")
            self.assertHas(await s.ok("find_nodes", category="curves"), "divide_curve - Places")
            self.assertIn("There is no category", await s.fail("find_nodes", category="zzz"))
            self.assertIn("Nothing matches", await s.ok("find_nodes", query="xylophone"))
            self.assertHas(await s.ok("describe_nodes", ids=["slider", "divide_curv"]), "typed in only", "no such node", "divide_curve")
            out = Path(self.dir) / "parts.dxf"
            self.assertHas(await s.ok("save_cut_file", file=str(out)), "Saved", "1 cutting line")
            self.assertEqual(out.read_bytes(), b"0\r\nEOF\r\n")
            self.assertIn("exists already", await s.fail("save_cut_file", file=str(out)))
            self.assertIn("must end in", await s.fail("save_cut_file", file=str(out.with_suffix(".bat"))))
            self.assertIn("full path", await s.fail("save_cut_file", file="parts.dxf"))

            t = await s.ok("check_recipe", recipe=GRAPH)
            self.assertHas(t, "OK: 3 nodes", "warning pts (divide_curve): Short curve", "part Posts [#ff0000]: 72 pieces", "pts: point 6x12", "n: number = 11")
            self.assertNotIn("without SketchUp", t)
            self.assertIn("OK", await s.ok("check_recipe", recipe="```json\n" + json.dumps(GRAPH) + "\n```"))
            self.assertIn("not valid JSON", await s.fail("check_recipe", recipe="{oops"))
            self.assertIn('"nodes" list', await s.fail("check_recipe", recipe={"name": "x"}))

            t = await s.ok("create_component", recipe=GRAPH, position=[1, 2, 3], name="Mine")
            self.assertHas(t, 'Created "Rail", ref 42', "in the model: faces 432, copies 72")
            self.assertEqual(su.calls[-1], ("create", {"graph": GRAPH, "name": "Mine", "position": [1.0, 2.0, 3.0]}))
            t = await s.ok("create_component", recipe={**GRAPH, "name": "Broken"})
            self.assertHas(t, "HAS ERRORS", "ERROR pts (divide_curve): curve needs", "Not reached because of the errors above: out", "Repair it with edit_recipe")

            t = await s.ok("get_recipe")
            self.assertEqual(su.calls[-1], ("get", {}))
            self.assertNotIn('"pos"', t)
            self.assertEqual(json.loads(t.split("\n", 1)[1])["nodes"][0]["id"], "n")
            self.assertIn("nope", await s.fail("get_recipe", ref="nope"))

            ops = [{"op": "set", "id": "n", "inputs": {"value": 5, "min": None}}]
            self.assertIn('Edited "Rail", ref 42', await s.ok("edit_recipe", edits=ops, ref="42"))
            self.assertEqual(su.calls[-1], ("edit", {"ref": "42", "ops": ops}))
            self.assertIn("Replaced", await s.ok("edit_recipe", recipe=GRAPH, ref="42"))
            self.assertIn("either edits or", await s.fail("edit_recipe", recipe=GRAPH, edits=ops))
            self.assertIn("Give a list of edits", await s.fail("edit_recipe"))

            self.assertHas(await s.ok("set_values", values={"n": 7}), "Set n = 7 on ref 42", "OK")
            self.assertHas(await s.ok("inspect_node", node="pts", limit=2), "pts.points: point 12, 12 in all", "(1, 0, 0)", "... 10 more")
            self.assertIn("ref 43", await s.ok("make_variant", values={"n": 9}, name="B"))
            self.assertIn('"Rail"', await s.ok("list_components"))
            self.assertIn('cover "Roof cover" = 40 [0..100], shown only when Roof is on (hidden now)', await s.ok("list_components"))
            self.assertIn("ref 42", await s.ok("place_example", id="stair"))
            r = await s.raw("screenshot", ref="42", view="top")
            self.assertEqual((r.content[0].type, r.content[0].mime_type, r.content[0].data), ("image", "image/png", PNG))
            self.assertTrue((await s.raw("screenshot", view="sideways")).is_error)
            self.assertIn("Removed 42", await s.ok("remove_component", ref="42"))
            self.assertIn("open", await s.ok("open_editor"))
            examples = await s.ok("list_examples")
            first = examples.split(" - ")[0]
            if (ROOT / "cricket/examples" / f"{first}.json").exists():
                json.loads(await s.ok("get_example", id=first))
            self.assertIn("no example 'zzz'", await s.fail("get_example", id="zzz"))

    async def scenario_bad_registry_entries_are_skipped_and_newest_wins(self):
        now = time.time()
        self.sketchup(name="Old", started=now - 100)
        self.sketchup(name="Newer", started=now - 50)
        self.sketchup(name="Wrong token", started=now, registered="other")
        self.sketchup(name="Hangs", started=now + 1, silent=True)
        register(self.dir, free_port(), os.getpid(), "t", now + 2)      # nothing listens there
        register(self.dir, free_port(), 999_999_99, "t", now + 3)       # process gone
        (Path(self.dir) / "cricket/bridges/junk.json").write_text("not json")
        async with Session(self.dir) as s:
            self.assertIn("Model: Newer", await s.ok("status"))

    async def scenario_only_a_wrong_token_or_a_hanging_bridge(self):
        wrong = self.sketchup(registered="other")
        async with Session(self.dir) as s:
            self.assertIn("Open SketchUp 2027", await s.ok("status"))
            wrong.file.unlink()
            self.sketchup(silent=True)
            self.assertIn("not answering", await s.fail("list_components"))

    async def scenario_bridge_dies_and_comes_back(self):
        su = self.sketchup()
        async with Session(self.dir) as s:
            self.assertIn("Connected", await s.ok("status"))
            su.die_on = "edit"
            t = await s.fail("edit_recipe", edits=[{"op": "remove", "id": "n"}])
            self.assertIn("may or may not have been done", t)
            self.assertIn("Open SketchUp 2027", await s.fail("get_recipe"))
            self.sketchup(name="Second", token="new", started=time.time() + 5)
            self.assertIn("Model: Second", await s.ok("status"))
            self.assertIn("Edited", await s.ok("edit_recipe", edits=[{"op": "remove", "id": "n"}]))

    async def scenario_several_windows_are_named_and_can_be_chosen(self):
        self.sketchup(name="House", started=1)
        self.sketchup(name="Stadium")
        async with Session(self.dir) as s:
            self.assertHas(await s.ok("status"), "Model: Stadium", "OTHER WINDOWS ARE OPEN", "'House'")
            self.assertHas(await s.ok("status", model="house.skp"), "Model: House", "'Stadium'")
            self.assertIn("Model: House", await s.ok("status"))
            self.assertHas(await s.fail("status", model="Garage"), "no open window", "'House'", "'Stadium'")
            self.assertIn("Model: House", await s.ok("status"))

    async def scenario_a_read_moves_to_the_next_sketchup(self):
        self.sketchup(name="Old", started=1)
        su = self.sketchup(name="New")
        async with Session(self.dir) as s:
            self.assertIn("New", await s.ok("status"))
            su.die_on = "get"
            self.assertIn("ref 42", await s.ok("get_recipe"))
            self.assertIn("Old", await s.ok("status"))

    async def scenario_without_sketchup_and_without_ruby(self):
        async with Session(self.dir, PATH=os.environ.get("SystemRoot", "/nowhere")) as s:
            self.assertIn("Open SketchUp 2027", await s.ok("status"))
            for name, args in [("find_nodes", {"query": "loft"}), ("check_recipe", {"recipe": GRAPH}), ("create_component", {"recipe": GRAPH}),
                               ("screenshot", {}), ("set_values", {"values": {"a": 1}}), ("remove_component", {"ref": "1"})]:
                self.assertIn("Open SketchUp 2027", await s.fail(name, **args), name)

    @unittest.skipUnless(RUBY, "Ruby is not installed")
    async def scenario_offline_engine(self):
        async with Session(self.dir) as s:
            self.assertIn("work without SketchUp", await s.ok("status"))
            t = await s.ok("find_nodes", query="number slider")
            self.assertHas(t, "slider - ", "without SketchUp")
            self.assertTrue(t.startswith("slider"))
            self.assertIn("geometry: geometry, any nesting, required", await s.ok("describe_nodes", ids=["output"]))
            t = await s.ok("check_recipe", recipe={"name": "Bad", "nodes": [
                {"id": "a", "type": "slider", "inputs": {"value": 4}}, {"id": "o", "type": "output", "inputs": {"geometry": "@aa.value"}}]})
            self.assertHas(t, "HAS ERRORS", "Did you mean 'a'", "without SketchUp")
            self.assertIn("Did you mean 'slider'", await s.fail("check_recipe", recipe={"nodes": [{"id": "a", "type": "slidr"}]}))
            self.assertIn("Open SketchUp 2027", await s.fail("create_component", recipe=GRAPH))

            # The worked example that teaches recipe writing must really work.
            text = s.client.instructions
            self.assertLessEqual(len(text.splitlines()), 60)
            example = json.loads(re.search(r"```json\n(.*?)```", text, re.S).group(1))
            r = await s.raw("check_recipe", recipe=example, picture_view="iso")
            self.assertFalse(r.is_error, r.content)
            self.assertHas(r.content[0].text, "OK", "closed solid")
            self.assertNotIn("warning", r.content[0].text)
            self.assertEqual(r.content[1].mime_type, "image/png")
            self.assertTrue(base64.b64decode(r.content[1].data).startswith(b"\x89PNG"))


@unittest.skipUnless(RUBY, "Ruby is not installed")
class DocsTest(unittest.TestCase):
    """Everything the guides name must exist, and every recipe in them must run cleanly."""

    FIELDS = {"id", "type", "label", "publish", "show_when", "number_box", "handle", "inputs", "note", "pos", "doc", "groups", "true", "false", "_"}

    @classmethod
    def setUpClass(cls):
        sys.path.insert(0, str(ROOT / "mcp"))
        import cricket_mcp
        cls.server = cricket_mcp
        cls.nodes = {n["id"]: n for n in cricket_mcp.engine("nodes")}
        cls.guide = (ROOT / "docs/RECIPES.md").read_text("utf-8")

    def test_files_of_the_user_are_not_shown(self):
        nodes = [{"id": "t", "type": "table_file", "inputs": {"name": "Private.xlsx", "data": {"rows": [["Client", "Price"], ["Jansen", 999]]}}},
                 {"id": "c", "type": "table_file", "inputs": {"data": "Client;Price\nJansen;999"}},
                 {"id": "w", "type": "table_file", "inputs": {"data": "@t.rows"}},
                 {"id": "p", "type": "picture", "label": "Private holiday", "inputs": {"image": "data:image/png;base64,QUJD"}}]
        g = {"nodes": nodes, "blocks": {"my:x": {"name": "X", "nodes": nodes}}}
        text = self.server.recipe_text(g)
        for secret in ("Jansen", "999", "Client", "Private", "QUJD"):
            self.assertNotIn(secret, text)
        self.assertIn("a table of 2 rows", text)
        self.assertIn("Jansen", self.server.recipe_text(g, tables=True))
        self.assertIn("Jansen", json.dumps(g), "the recipe itself is not changed")

    def port_names(self, node):
        return {p["name"] for p in self.nodes[node]["inputs"] + self.nodes[node]["outputs"]}

    def test_recipes_in_the_guide_run(self):
        recipes = [json.loads(b) for b in re.findall(r"```json\n(.*?)```", self.guide, re.S)]
        self.assertGreaterEqual(len(recipes), 5)
        for g in recipes:
            with self.subTest(g["name"]):
                r = self.server.engine("check", {"graph": g})
                self.assertTrue(r["report"]["ok"], self.server.report_text(r["report"]))
                self.assertFalse([n["warning"] for n in r["report"]["nodes"].values() if n.get("warning")])
                for p in r["parts"]:
                    self.assertIn("closed solid", p["text"])
                    self.assertNotIn("INSIDE OUT", p["text"])

    def test_names_in_the_guide_exist(self):
        prose = re.sub(r"```.*?```", "", self.guide, flags=re.S)
        ports = {p for n in self.nodes for p in self.port_names(n)}
        for word in re.findall(r"`([a-z][a-z0-9_]*(?:\.[a-z_]+)?)`", prose):
            node, _, port = word.partition(".")
            with self.subTest(word):
                if port:
                    self.assertIn(node, self.nodes)
                    self.assertIn(port, self.port_names(node))
                elif node not in self.FIELDS:
                    self.assertTrue(node in self.nodes or node in ports)

    def test_names_in_the_instructions_exist(self):
        text = self.server.INSTRUCTIONS
        for node, port in re.findall(r"\b([a-z_]{4,})\.([a-z_]+)\b", re.sub(r"```.*?```", "", text, flags=re.S)):
            self.assertIn(port, self.port_names(node), f"{node}.{port}")
        for node in ("cross", "divide_curve", "place", "output", "formula", "remap", "curve_map", "slider"):
            self.assertIn(node, self.nodes)
            self.assertIn(node, text)
        self.assertLessEqual({"shape", "planes", "scale", "turn", "colours"}, self.port_names("place"))

    def test_search_finds_the_obvious_node(self):
        specs = list(self.nodes.values())
        for query, want in {"points along a curve": "divide_curve", "loft": "loft", "sweep a profile": "sweep", "number slider": "slider",
                            "expression": "formula", "graph mapper": "curve_map", "copy a shape onto planes": "place", "twist": "twist",
                            "pipe": "pipe", "attractor": "attractor", "facade panels": "panels", "random numbers": "random",
                            "extrude an outline": "extrude", "bake": "output", "box": "box", "sine wave": "wave"}.items():
            with self.subTest(query):
                self.assertIn(want, [n["id"] for n in self.server.rank(specs, query, 4)])

    def test_node_reference_is_current(self):
        text = (ROOT / "docs/NODES.md").read_text("utf-8")
        missing = [i for i in self.nodes if f"### `{i}`" not in text]
        self.assertFalse(missing, "run: ruby tools/node_docs.rb")


if __name__ == "__main__":
    unittest.main()
