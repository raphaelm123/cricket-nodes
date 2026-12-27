// The slow part of SolidCut.combine (cricket/geom/solid_cut.rb), compiled: splits the faces of two solids along each other
// and keeps the pieces inside or outside. Build with compiled/build.bat.
#include "shared.h"

namespace {

const double WELD = 1e-3;

struct Tri { V a, b, c, n; double d; Box box; };
struct Shape { Pts verts; std::vector<Loops> faces; std::vector<std::vector<Loop>> tris; };
typedef std::vector<const Tri*> Near;

Pts points_of(const Loop& l, const Pts& verts) { Pts p; p.reserve(l.size()); for (int v : l) p.push_back(verts[v]); return p; }

// The triangles of a solid, found quickly by place.
struct Skin {
  std::vector<Tri> tris;
  Box all;
  double cell;
  std::unordered_map<Cell, std::vector<int>, MixCell> grid;
  std::vector<int> big;
  Known known;

  Skin(const Shape& m, const V& u, const V& v, const V& ray) {
    for (size_t f = 0; f < m.faces.size(); f++) {
      const V n = unit(area_vector(points_of(m.faces[f][0], m.verts)));
      for (const Loop& t : m.tris[f]) {
        const V a = m.verts[t[0]], b = m.verts[t[1]], c = m.verts[t[2]], x = cross(b - a, c - a);
        if (len(x) < 1e-9) continue;
        const V k = m.faces[f][0].size() > 3 ? n : unit(x);
        tris.push_back({a, b, c, k, dot(k, a), bounds({a, b, c})});
      }
    }
    all = bounds(m.verts);
    cell = std::max(len(all.hi - all.lo) / std::sqrt(double(tris.size() + 8)), 1e-3);
    known.lo = all.lo; known.hi = all.hi; known.u = u; known.v = v; known.ray = ray; known.cell = cell;
    const V e = {NEAR_, NEAR_, NEAR_};
    for (size_t i = 0; i < tris.size(); i++) {
      const Tri& t = tris[i];
      known.add(t.a, t.b, t.c);
      const Cell p = key(t.box.lo - e), q = key(t.box.hi + e);
      if (room(p, q) > 200) { big.push_back(int(i)); continue; }
      for (int64_t x = p.x; x <= q.x; x++) for (int64_t y = p.y; y <= q.y; y++) for (int64_t z = p.z; z <= q.z; z++) grid[{x, y, z}].push_back(int(i));
    }
  }
  static double room(const Cell& p, const Cell& q) { return double(q.x - p.x + 1) * double(q.y - p.y + 1) * double(q.z - p.z + 1); }
  int64_t at(double x) const { return whole(std::floor(x / cell)); }
  Cell key(const V& p) const { return {at(p.x), at(p.y), at(p.z)}; }

  // Triangles whose box touches the box. In the same order as in Ruby: it decides which cut comes first.
  Near near(const Box& b) const {
    Near out;
    if (apart(b, all, NEAR_)) return out;
    const Cell p = key({std::max(b.lo.x, all.lo.x), std::max(b.lo.y, all.lo.y), std::max(b.lo.z, all.lo.z)});
    const Cell q = key({std::min(b.hi.x, all.hi.x), std::min(b.hi.y, all.hi.y), std::min(b.hi.z, all.hi.z)});
    auto take = [&](int i) { if (!apart(b, tris[i].box, NEAR_)) out.push_back(&tris[i]); };
    if (room(p, q) > double(grid.size())) { for (size_t i = 0; i < tris.size(); i++) take(int(i)); return out; }
    std::vector<char> found(tris.size(), 0);
    for (int i : big) take(i);
    for (int64_t x = p.x; x <= q.x; x++) for (int64_t y = p.y; y <= q.y; y++) for (int64_t z = p.z; z <= q.z; z++) {
      auto f = grid.find({x, y, z});
      if (f != grid.end()) for (int i : f->second) if (!found[i]) { found[i] = 1; take(i); }
    }
    return out;
  }
};

bool one_side(const double* s, size_t n) {
  bool up = true, low = true;
  for (size_t i = 0; i < n; i++) { if (!(s[i] > NEAR_)) up = false; if (!(s[i] < -NEAR_)) low = false; }
  return up || low;
}

bool touches(const Pts& pts, const V& n, const Tri& t) {
  const double d = dot(n, pts[0]), s[3] = {dot(n, t.a) - d, dot(n, t.b) - d, dot(n, t.c) - d};
  if (one_side(s, 3)) return false;
  bool up = true, low = true;
  for (const V& p : pts) { const double x = dot(t.n, p) - t.d; if (!(x > NEAR_)) up = false; if (!(x < -NEAR_)) low = false; }
  return !(up || low);
}

bool within(const V& p, const Tri& t, double slack) {
  auto ok = [&](const V& a, const V& b) { return dot(cross(b - a, p - a), t.n) >= -slack * len(b - a); };
  return ok(t.a, t.b) && ok(t.b, t.c) && ok(t.c, t.a);
}

// Does a triangle in the same plane lie over this piece?
bool cover(const Pts& pts, const Tri& t, const Plane* ways) {
  for (int w = 0; w < 3; w++) {
    bool off = true;
    for (const V& p : pts) if (!(dot(ways[w].n, p) >= ways[w].d - NEAR_)) { off = false; break; }
    if (off) return false;
  }
  const V area = area_vector(pts);
  for (size_t i = 0; i < pts.size(); i++) {
    const V k = unit(cross(pts[i] - pts[i ? i - 1 : pts.size() - 1], area));
    if ((k.x * k.x) + (k.y * k.y) + (k.z * k.z) < 1e-18) continue;
    if (dot(k, t.a - pts[i]) >= -NEAR_ && dot(k, t.b - pts[i]) >= -NEAR_ && dot(k, t.c - pts[i]) >= -NEAR_) return false;
  }
  return true;
}

bool reach(const Pts& pts, const V& n, double d, const V& line, double& lo, double& hi) {
  std::vector<double> s;
  for (const V& p : pts) s.push_back(dot(n, p) - d);
  bool any = false;
  auto take = [&](double x) { if (!any) { lo = hi = x; any = true; } else { lo = std::min(lo, x); hi = std::max(hi, x); } };
  for (size_t i = 0; i < pts.size(); i++) {
    const size_t j = i ? i - 1 : pts.size() - 1;
    if (std::fabs(s[i]) <= NEAR_) take(dot(line, pts[i]));
    if ((s[j] > NEAR_ && s[i] < -NEAR_) || (s[j] < -NEAR_ && s[i] > NEAR_)) take(dot(line, lerp(pts[j], pts[i], s[j] / (s[j] - s[i]))));
  }
  return any;
}

// Both cross the line where their planes meet. Do they do so in the same place?
bool meet(const Pts& pts, const V& n, const Tri& t) {
  const V line = unit(cross(n, t.n));
  double a, b, c, d;
  return reach(pts, t.n, t.d, line, a, b) && reach({t.a, t.b, t.c}, n, dot(n, pts[0]), line, c, d) && a < d - NEAR_ && c < b - NEAR_;
}

void in_two(const Pts& pts, const Plane& k, std::vector<Pts>& out) {
  std::vector<double> s;
  bool up = true, low = true;
  for (const V& p : pts) { const double x = dot(k.n, p) - k.d; s.push_back(x); if (!(x >= -NEAR_)) up = false; if (!(x <= NEAR_)) low = false; }
  if (up || low) { out.push_back(pts); return; }
  Pts a, b;
  halves(pts, s, a, b, NEAR_);
  for (Pts* l : {&a, &b}) if (l->size() > 2 && len(area_vector(*l)) > 1e-11) out.push_back(std::move(*l));
}

// Cuts a piece along every triangle that really runs through it.
void split(const Pts& first, const V& n, const Near& tris, std::vector<Pts>& out) {
  struct Todo { Pts pts; Near list; };
  std::vector<Todo> todo;
  todo.push_back({first, tris});
  size_t steps = 0;
  while (!todo.empty()) {
    if (++steps > 5000000) throw std::runtime_error("long");
    const Todo now = std::move(todo.back());
    todo.pop_back();
    std::vector<Pts> made;
    size_t from = 0;
    while (from < now.list.size()) {
      const Tri& t = *now.list[from++];
      if (!touches(now.pts, n, t)) continue;
      made.assign(1, now.pts);
      if (std::fabs(dot(t.n, n)) > 0.999999) {
        auto side = [&](const V& a, const V& b) { const V k = unit(cross(b - a, t.n)); return Plane{k, dot(k, a)}; };
        const Plane ways[3] = {side(t.a, t.b), side(t.b, t.c), side(t.c, t.a)};
        if (!cover(now.pts, t, ways)) { made.clear(); continue; }
        for (const Plane& w : ways) { std::vector<Pts> next; for (const Pts& q : made) in_two(q, w, next); made.swap(next); }
      } else {
        if (!meet(now.pts, n, t)) { made.clear(); continue; }
        std::vector<Pts> next;
        in_two(now.pts, {t.n, t.d}, next);
        made.swap(next);
      }
      if (made.size() > 1) break;
      made.clear();
    }
    if (made.empty()) { out.push_back(now.pts); continue; }
    for (Pts& q : made) {
      const Box box = bounds(q);
      Near list;
      for (size_t i = from; i < now.list.size(); i++) if (!apart(box, now.list[i]->box, NEAR_)) list.push_back(now.list[i]);
      todo.push_back({std::move(q), std::move(list)});
    }
  }
}

V centroid(const Pts& p) {
  const V n = area_vector(p);
  if (p.size() < 4 || (n.x * n.x) + (n.y * n.y) + (n.z * n.z) < 1e-12) {
    V s = {0, 0, 0};
    for (const V& q : p) s = s + q;
    return s / double(p.size());
  }
  double sum = 0;
  V c = {0, 0, 0};
  for (size_t i = 1; i + 1 < p.size(); i++) {
    const V u = p[i] - p[0], v = p[i + 1] - p[0];
    const double w = dot(cross(u, v), n);
    c = c + ((u + v) * (w / 3));
    sum += w;
  }
  return p[0] + (c / sum);
}

struct Kept { V n; bool whole; std::vector<Pts> loops; };

// The pieces of m inside (or outside) the other solid, by face. level: 1 keeps pieces on its skin that face the same way,
// -1 the opposite way, 0 none.
void pieces(const Shape& m, const Skin& skin, bool inside, int level, bool turn, std::vector<Kept>& out) {
  auto keep = [&](Kept k) {
    if (turn) { k.n = k.n * -1.0; for (Pts& l : k.loops) std::reverse(l.begin(), l.end()); }
    out.push_back(std::move(k));
  };
  for (size_t f = 0; f < m.faces.size(); f++) {
    const Pts rim = points_of(m.faces[f][0], m.verts);
    const V n = unit(area_vector(rim));
    Near tris = skin.near(bounds(rim));
    tris.erase(std::remove_if(tris.begin(), tris.end(), [&](const Tri* t) { return !touches(rim, n, *t); }), tris.end());
    if (tris.empty()) {
      if (m.tris[f].empty()) throw std::runtime_error("no triangles");
      const Pts c = points_of(m.tris[f][0], m.verts);
      if (skin.known.inside((c[0] + c[1] + c[2]) / 3.0) != inside) continue;
      Kept k = {n, true, {}};
      for (const Loop& l : m.faces[f]) k.loops.push_back(points_of(l, m.verts));
      keep(std::move(k));
      continue;
    }
    Near flat;
    for (const Tri* q : tris) if (std::fabs(dot(q->n, n)) > 0.999999 && std::fabs(dot(q->n, rim[0]) - q->d) < NEAR_ * 5) flat.push_back(q);
    Kept k = {n, false, {}};
    for (const Loop& t : m.tris[f]) {
      std::vector<Pts> parts;
      split(points_of(t, m.verts), n, tris, parts);
      for (Pts& p : parts) {
        const V c = centroid(p);
        const Tri* on = nullptr;
        for (const Tri* q : flat) if (within(c, *q, NEAR_)) { on = q; break; }
        if (on ? level == (dot(on->n, n) > 0 ? 1 : -1) : skin.known.inside(c) == inside) k.loops.push_back(std::move(p));
      }
    }
    if (!k.loops.empty()) keep(std::move(k));
  }
}

Shape read_shape(Reader& in) {
  Shape m;
  m.verts = in.points(in.count());
  for (const V& p : m.verts) if (!std::isfinite(p.x) || !std::isfinite(p.y) || !std::isfinite(p.z)) throw std::runtime_error("point");
  m.faces.resize(in.count());
  m.tris.resize(m.faces.size());
  if (m.verts.empty() || m.faces.empty()) throw std::runtime_error("empty");
  for (size_t f = 0; f < m.faces.size(); f++) {
    m.faces[f].resize(in.count());
    if (m.faces[f].empty()) throw std::runtime_error("face");
    for (Loop& l : m.faces[f]) { l.resize(in.count()); if (l.empty()) throw std::runtime_error("loop"); for (int& v : l) v = in.index(m.verts.size()); }
    m.tris[f].resize(in.count());
    for (Loop& t : m.tris[f]) { t.resize(3); for (int& v : t) v = in.index(m.verts.size()); }
  }
  return m;
}

void combine(Reader& in, std::vector<double>& od, std::vector<int32_t>& oi) {
  const int way = in.whole(); // 0 cut, 1 join, 2 overlap
  if (way < 0 || way > 2) throw std::runtime_error("way");
  const V u = in.point(), v = in.point(), ray = in.point();
  const Shape a = read_shape(in), b = read_shape(in);
  std::vector<Kept> kept;
  pieces(a, Skin(b, u, v, ray), way == 2, way ? 1 : -1, false, kept);
  pieces(b, Skin(a, u, v, ray), way != 1, 0, way == 0, kept);
  Pts verts;
  Collector add(verts, WELD);
  std::vector<Group> groups;
  for (const Kept& k : kept) {
    Group g = {k.n, {}, k.whole};
    for (const Pts& p : k.loops) { Loop l; for (const V& q : p) l.push_back(add.add(q)); l = clean(l); if (l.size() > 2) g.loops.push_back(std::move(l)); }
    groups.push_back(std::move(g));
  }
  std::vector<int> all(verts.size());
  for (size_t i = 0; i < all.size(); i++) all[i] = int(i);
  share_points(verts, groups, all, WELD);
  oi.push_back(int32_t(verts.size()));
  for (const V& p : verts) put(p, od);
  write(groups, od, oi);
}

}  // namespace

API int32_t cricket_combine(const double* d, int64_t dn, const int32_t* i, int64_t in, int64_t* out) { return run(combine, d, dn, i, in, out); }
