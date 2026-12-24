"""Reads a DXF from the Cutting file node with another program (pip install ezdxf). python test/cutting_check.py file.dxf"""
import collections, sys
import ezdxf
from ezdxf import bbox

doc = ezdxf.readfile(sys.argv[1])
audit = doc.audit()
space = doc.modelspace()
print("errors", len(audit.errors), "| repairs", len(audit.fixes), "| unit", {4: "mm"}.get(doc.units, doc.units), "| size", [round(v, 3) for v in bbox.extents(space).size][:2])
print(dict(collections.Counter(f"{e.dxftype()} on {e.dxf.layer}" for e in space)))
print("radii", sorted(round(e.dxf.radius, 6) for e in space.query("CIRCLE"))[:20])
bent = [round(e.dxf.radius, 4) for p in space.query("POLYLINE") for e in p.virtual_entities() if e.dxftype() == "ARC"]
print("arcs", len(bent), "radii", sorted(set(bent))[:20])
sys.exit(bool(audit.errors))
