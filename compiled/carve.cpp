// The slow middle part of SolidCut.carve (cricket/geom/solid_cut.rb), compiled. Build with compiled/build.bat.
#include "shared.h"

namespace {

const double FIT = 5e-5, EVEN = 1e-7, SPREAD = 1e-3;

struct Hull { std::vector<Plane> planes; Box box; std::vector<Pts> loops; };


bool lies_in(const Pts& pts, const V& n, const Plane& k) {
  if (!(dot(k.n, n) > 0.999999)) return false;
  for (const V& p : pts) if (!(std::fabs(dot(k.n, p) - k.d) < NEAR_ * 5)) return false;
  return true;
}

// What of a piece is outside a hull. false: the piece was not touched.
bool outside(const Pts& pts, const V& n, const std::vector<Plane>& planes, std::vector<Pts>& out) {
  std::vector<Pts> gone;
  Pts rest = pts, up, low;
  std::vector<double> s;
  for (const Plane& k : planes) {
    if (lies_in(rest, n, k)) continue;
    s.clear();
    bool off = true, in = true;
    for (const V& p : rest) { double x = dot(k.n, p) - k.d; s.push_back(x); if (!(x >= -EVEN)) off = false; if (!(x <= EVEN)) in = false; }
    if (off) { out.push_back(pts); return false; }
    if (in) continue;
    if (!halves(rest, s, up, low, EVEN)) continue;
    gone.push_back(up);
    rest = low;
  }
  for (Pts& g : gone) out.push_back(std::move(g));
  return true;
}

struct Wall { V n; std::vector<std::pair<int, int>> edges; };


// Two faces of a hull that almost lie in line: points a hair apart along their edge become one.
std::unordered_map<int, int> one_corner(const std::vector<Hull>& hulls, const std::vector<Loops>& rims, const std::vector<int>& all, const Pts& verts, int old) {
  std::unordered_map<int, int> same;
  for (size_t h = 0; h < hulls.size(); h++) {
    std::vector<int> close;
    for (int v : all) if (!apart({verts[v], verts[v]}, hulls[h].box, FIT)) close.push_back(v);
    std::vector<std::vector<int>> on;
    for (const Plane& k : hulls[h].planes) { on.emplace_back(); for (int v : close) if (std::fabs(dot(k.n, verts[v]) - k.d) < FIT) on.back().push_back(v); }
    ByPair<int> at;
    std::vector<std::pair<int, int>> keys;
    for (size_t f = 0; f < rims[h].size(); f++) {
      const Loop& r = rims[h][f];
      for (size_t k = 0; k < r.size(); k++) {
        int a = r[k ? k - 1 : r.size() - 1], b = r[k];
        if (at.find(pair(a, b)) == at.end()) keys.push_back({a, b});
        at[pair(a, b)] = int(f);
      }
    }
    for (auto& e : keys) {
      int a = e.first, b = e.second;
      if (a > b) continue;
      auto back = at.find(pair(b, a));
      if (back == at.end()) continue;
      std::unordered_set<int> other(on[back->second].begin(), on[back->second].end());
      std::vector<std::pair<double, int>> list;
      const V way = unit(verts[b] - verts[a]);
      for (int v : on[at[pair(a, b)]]) if (other.count(v)) list.push_back({dot(way, verts[v]), v});
      if (list.size() < 2) continue;
      std::sort(list.begin(), list.end());
      for (size_t i = 0; i < list.size();) {
        size_t j = i + 1;
        while (j < list.size() && !(dist(verts[list[j - 1].second], verts[list[j].second]) > SPREAD)) j++;
        int keep = list[i].second;
        for (size_t k = i; k < j; k++) keep = std::min(keep, list[k].second);
        for (size_t k = i; k < j; k++) if (list[k].second != keep && list[k].second >= old) same[list[k].second] = keep;
        i = j;
      }
    }
  }
  return same;
}

void walls_of(const Hull& hull, const Loops& rims, const std::vector<std::pair<int, int>>& open, const Pts& verts, const Known& skin, std::vector<Wall>& out) {
  std::vector<std::pair<int, int>> near;
  std::vector<int> on;
  std::unordered_set<int> on_skin;
  for (auto& e : open) {
    if (apart({verts[e.first], verts[e.first]}, hull.box, FIT) || apart({verts[e.second], verts[e.second]}, hull.box, FIT)) continue;
    near.push_back(e);
    for (int v : {e.first, e.second}) if (on_skin.insert(v).second) on.push_back(v);
  }
  std::unordered_map<int, bool> state;
  ByPair<const Plane*> beside;
  for (size_t f = 0; f < rims.size(); f++) for (size_t i = 0; i < rims[f].size(); i++) beside[pair(rims[f][i], rims[f][i ? i - 1 : rims[f].size() - 1])] = &hull.planes[f];
  for (size_t f = 0; f < hull.planes.size(); f++) {
    const V n = hull.planes[f].n;
    const double d = hull.planes[f].d;
    const Loop& rim = rims[f];
    std::vector<int> flat;
    std::unordered_set<int> is_flat;
    for (int v : on) if (std::fabs(dot(n, verts[v]) - d) < FIT) { flat.push_back(v); is_flat.insert(v); }
    std::vector<std::pair<int, int>> edges;
    std::unordered_map<int, std::vector<uint64_t>> along;
    for (size_t r = 0; r < rim.size(); r++) {
      int a = rim[r ? r - 1 : rim.size() - 1], b = rim[r];
      const V p = verts[a];
      V way = verts[b] - p;
      double lng = len(way);
      way = way / lng;
      auto bs = beside.find(pair(a, b));
      const Plane* k = bs == beside.end() ? nullptr : bs->second;
      std::vector<std::pair<double, int>> spots;
      for (int v : flat) {
        const V q = verts[v] - p;
        double s = dot(q, way);
        if (!(s > -FIT && s < lng + FIT)) continue;
        double off = len(q - (way * s));
        if (off < FIT || (k && off < SPREAD && std::fabs(dot(k->n, verts[v]) - k->d) < FIT)) { spots.push_back({s, v}); along[v].push_back(pair(a, b)); }
      }
      std::sort(spots.begin(), spots.end());
      Loop chain = {a};
      for (auto& s : spots) if (s.second != a && s.second != b) chain.push_back(s.second);
      chain.push_back(b);
      const V into = cross(n, way);
      for (size_t i = 0; i + 1 < chain.size(); i++) {
        int u = chain[i], v = chain[i + 1];
        // Edges that meet in a corner away from the skin are all inside, or all outside.
        const bool fu = !on_skin.count(u), fv = !on_skin.count(v);
        bool within;
        if (fu && state.count(u)) within = state[u];
        else if (fv && state.count(v)) within = state[v];
        else {
          const V mid = lerp(verts[u], verts[v], 0.5) + (into * 0.01);
          within = skin.inside(mid + (n * 0.01)) && skin.inside(mid - (n * 0.01));
        }
        if (fu) state[u] = within;
        if (fv) state[v] = within;
        if (within) edges.push_back({v, u}); // seen from the solid, the wall faces the other way
      }
    }
    for (auto& e : near) {
      if (!is_flat.count(e.first) || !is_flat.count(e.second)) continue;
      auto x = along.find(e.first), y = along.find(e.second);
      bool seen = false; // runs along a side: seen to above
      if (x != along.end() && y != along.end()) for (uint64_t s : x->second) if (std::find(y->second.begin(), y->second.end(), s) != y->second.end()) { seen = true; break; }
      if (!seen) edges.push_back({e.second, e.first});
    }
    if (!edges.empty()) out.push_back({n * -1.0, std::move(edges)});
  }
}

void carve(Reader& in, std::vector<double>& od, std::vector<int32_t>& oi) {
  Pts verts = in.points(in.count());
  const int old = int(verts.size());
  std::vector<Loops> faces(in.count());
  for (Loops& f : faces) { f.resize(in.count()); if (f.empty()) throw std::runtime_error("face"); for (Loop& l : f) { l.resize(in.count()); if (l.empty()) throw std::runtime_error("loop"); for (int& v : l) v = in.index(verts.size()); } }
  std::vector<Hull> hulls(in.count());
  for (Hull& h : hulls) {
    h.planes = in.planes();
    h.box.lo = in.point(); h.box.hi = in.point();
    h.loops.resize(h.planes.size());
    for (Pts& l : h.loops) { l = in.points(in.count()); if (l.empty()) throw std::runtime_error("loop"); }
  }
  // Faces near a hull, each with its triangles.
  std::vector<int> near(in.count());
  std::vector<std::vector<Loop>> tris(near.size());
  for (size_t i = 0; i < near.size(); i++) {
    near[i] = in.index(faces.size());
    tris[i].resize(in.count());
    for (Loop& t : tris[i]) { t.resize(3); for (int& v : t) v = in.index(verts.size()); }
  }
  Known known;
  known.lo = in.point(); known.hi = in.point(); known.u = in.point(); known.v = in.point(); known.ray = in.point(); known.cell = in.num();
  for (int n = in.count(); n > 0; n--) { V a = in.point(), b = in.point(), c = in.point(); known.add(a, b, c); }
  known.gone.resize(in.count());
  for (auto& g : known.gone) g = in.planes();

  // What is left of the skin outside the hulls.
  Collector add(verts, FIT);
  std::vector<Group> groups;
  for (size_t i = 0; i < near.size(); i++) {
    const Loops& f = faces[near[i]];
    std::vector<Pts> loops;
    for (const Loop& l : f) { Pts p; for (int v : l) p.push_back(verts[v]); loops.push_back(std::move(p)); }
    const V n = unit(area_vector(loops[0]));
    const Box box = bounds(loops[0]);
    std::vector<const Hull*> by;
    for (const Hull& h : hulls) {
      if (apart(h.box, box, NEAR_)) continue;
      bool clear = false;
      for (const Plane& k : h.planes) {
        bool off = true;
        for (const V& p : loops[0]) if (!(dot(k.n, p) >= k.d - EVEN)) { off = false; break; }
        if (off && !lies_in(loops[0], n, k)) { clear = true; break; }
      }
      if (!clear) by.push_back(&h);
    }
    bool cut = false;
    std::vector<Pts> left;
    if (!by.empty()) for (const Loop& t : tris[i]) {
      std::vector<Pts> list = {{verts[t[0]], verts[t[1]], verts[t[2]]}};
      for (const Hull* h : by) {
        std::vector<Pts> next;
        for (const Pts& p : list) if (outside(p, n, h->planes, next)) cut = true;
        list.swap(next);
      }
      for (Pts& p : list) left.push_back(std::move(p));
    }
    if (cut && left.empty()) continue;
    const std::vector<Pts>& use = cut ? left : loops;
    Group g = {n, {}, !cut};
    for (const Pts& p : use) { Loop l; for (const V& q : p) l.push_back(add.add(q)); l = clean(l); if (l.size() > 2) g.loops.push_back(std::move(l)); }
    groups.push_back(std::move(g));
  }
  std::vector<Loops> rims;
  for (const Hull& h : hulls) { rims.emplace_back(); for (const Pts& l : h.loops) { Loop r; for (const V& p : l) r.push_back(add.add(p)); rims.back().push_back(std::move(r)); } }

  // Cutting leaves corners on the edges of cut faces. The faces next to those need them too.
  std::vector<char> close(faces.size(), 0), theirs(verts.size(), 0);
  for (int f : near) { close[f] = 1; for (const Loop& l : faces[f]) for (int v : l) theirs[v] = 1; }
  for (size_t f = 0; f < faces.size(); f++) {
    if (close[f]) continue;
    for (const Loop& l : faces[f]) { int k = 0; for (int v : l) k += theirs[v]; if (k > 1) { close[f] = 1; break; } }
    if (close[f]) groups.push_back({{0, 0, 0}, faces[f], true});
  }
  auto used = [&](bool with_rims) {
    std::vector<int> all;
    std::vector<char> had(verts.size(), 0);
    auto take = [&](const Loop& l) { for (int v : l) if (!had[v]) { had[v] = 1; all.push_back(v); } };
    for (const Group& g : groups) for (const Loop& l : g.loops) take(l);
    if (with_rims) for (const Loops& r : rims) for (const Loop& l : r) take(l);
    return all;
  };
  share_points(verts, groups, used(true), FIT);
  auto same = one_corner(hulls, rims, used(false), verts, old);
  if (!same.empty()) {
    std::vector<Group> kept;
    for (Group& g : groups) {
      Group k = {g.n, {}, g.whole};
      for (Loop& l : g.loops) { for (int& v : l) { auto s = same.find(v); if (s != same.end()) v = s->second; } Loop c = clean(l); if (c.size() > 2) k.loops.push_back(std::move(c)); }
      if (!k.loops.empty()) kept.push_back(std::move(k));
    }
    groups.swap(kept);
  }
  for (size_t f = 0; f < faces.size(); f++) if (!close[f]) groups.push_back({{0, 0, 0}, faces[f], true});

  ByPair<int> net;
  std::vector<std::pair<int, int>> keys, open;
  for (const Group& g : groups) for (const Loop& l : g.loops) for (size_t i = 0; i < l.size(); i++) {
    int a = l[i ? i - 1 : l.size() - 1], b = l[i];
    if (net[pair(a, b)]++ == 0) keys.push_back({a, b});
  }
  for (auto& e : keys) { auto o = net.find(pair(e.second, e.first)); if (net[pair(e.first, e.second)] > (o == net.end() ? 0 : o->second)) open.push_back(e); }
  std::vector<Wall> walls;
  for (size_t h = 0; h < hulls.size(); h++) walls_of(hulls[h], rims[h], open, verts, known, walls);

  for (size_t i = old; i < verts.size(); i++) put(verts[i], od);
  oi.push_back(int32_t(verts.size() - old));
  write(groups, od, oi);
  oi.push_back(int32_t(walls.size()));
  for (const Wall& w : walls) { put(w.n, od); oi.push_back(int32_t(w.edges.size())); for (auto& e : w.edges) { oi.push_back(e.first); oi.push_back(e.second); } }
}

}  // namespace

// Goes up whenever the meaning of a call changes, so that an old file is never used with new Ruby code.
API int32_t cricket_version() { return 4; }
API void cricket_free(void* p) { std::free(p); }
API int32_t cricket_carve(const double* d, int64_t dn, const int32_t* i, int64_t in, int64_t* out) { return run(carve, d, dn, i, in, out); }
