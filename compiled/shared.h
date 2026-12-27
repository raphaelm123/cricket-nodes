// What the compiled steps share. They do the same sums in the same order as the Ruby code, so they give exactly the same
// numbers. When something is odd a step says no, and the Ruby code does the work.
// Plain C calls only: it knows nothing about Ruby or SketchUp, so it fits every version of them.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#ifdef _WIN32
#define API extern "C" __declspec(dllexport)
#else
#define API extern "C" __attribute__((visibility("default")))
#endif

namespace {

const double NEAR_ = 1e-5;

struct V { double x, y, z; };
inline V operator+(const V& a, const V& b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline V operator-(const V& a, const V& b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline V operator*(const V& a, double s) { return {a.x * s, a.y * s, a.z * s}; }
inline V operator/(const V& a, double s) { return {a.x / s, a.y / s, a.z / s}; }
inline double dot(const V& a, const V& b) { return (a.x * b.x) + (a.y * b.y) + (a.z * b.z); }
inline V cross(const V& a, const V& b) { return {(a.y * b.z) - (a.z * b.y), (a.z * b.x) - (a.x * b.z), (a.x * b.y) - (a.y * b.x)}; }
inline double len(const V& a) { return std::sqrt((a.x * a.x) + (a.y * a.y) + (a.z * a.z)); }
inline double dist(const V& a, const V& b) { return len(a - b); }
inline V lerp(const V& a, const V& o, double t) { return {a.x + ((o.x - a.x) * t), a.y + ((o.y - a.y) * t), a.z + ((o.z - a.z) * t)}; }
inline V unit(const V& a) { double l = len(a); return l < 1e-12 ? a : V{a.x / l, a.y / l, a.z / l}; }
inline int order(const V& a, const V& b) { // like comparing [x, y, z] in Ruby
  if (a.x != b.x) return a.x < b.x ? -1 : 1;
  if (a.y != b.y) return a.y < b.y ? -1 : 1;
  if (a.z != b.z) return a.z < b.z ? -1 : 1;
  return 0;
}

typedef std::vector<V> Pts;
typedef std::vector<int> Loop;
typedef std::vector<Loop> Loops;

V area_vector(const Pts& p) {
  double x = 0, y = 0, z = 0, px = 0, py = 0, pz = 0;
  const V a = p[0];
  for (size_t i = 1; i < p.size(); i++) {
    double qx = p[i].x - a.x, qy = p[i].y - a.y, qz = p[i].z - a.z;
    x += (py * qz) - (pz * qy);
    y += (pz * qx) - (px * qz);
    z += (px * qy) - (py * qx);
    px = qx; py = qy; pz = qz;
  }
  return {x * 0.5, y * 0.5, z * 0.5};
}

struct Box { V lo, hi; };
Box bounds(const Pts& p) {
  Box b = {p[0], p[0]};
  for (const V& q : p) {
    b.lo.x = std::min(b.lo.x, q.x); b.lo.y = std::min(b.lo.y, q.y); b.lo.z = std::min(b.lo.z, q.z);
    b.hi.x = std::max(b.hi.x, q.x); b.hi.y = std::max(b.hi.y, q.y); b.hi.z = std::max(b.hi.z, q.z);
  }
  return b;
}
inline bool apart(const Box& p, const Box& q, double s) {
  return p.lo.x > q.hi.x + s || q.lo.x > p.hi.x + s || p.lo.y > q.hi.y + s || q.lo.y > p.hi.y + s || p.lo.z > q.hi.z + s || q.lo.z > p.hi.z + s;
}

struct Plane { V n; double d; };
inline uint64_t pair(int a, int b) { return (uint64_t(uint32_t(a)) << 32) | uint32_t(b); }
struct Mix { size_t operator()(uint64_t k) const { k ^= k >> 31; k *= 0x9E3779B97F4A7C15ull; return size_t(k ^ (k >> 32)); } };
template <class T> using ByPair = std::unordered_map<uint64_t, T, Mix>;

struct Cell { int64_t x, y, z; bool operator==(const Cell& o) const { return x == o.x && y == o.y && z == o.z; } };
struct MixCell { size_t operator()(const Cell& c) const { return Mix()(uint64_t(c.x) * 73856093u ^ uint64_t(c.y) * 19349663u ^ uint64_t(c.z) * 83492791u); } };

int64_t whole(double v) {
  if (!(std::fabs(v) < 9e15)) throw std::runtime_error("number");
  return int64_t(v);
}

// Gives a point its number. Points in the same place get the same one.
struct Collector {
  Pts& verts;
  const double fit;
  std::unordered_map<Cell, int, MixCell> cells;
  Collector(Pts& v, double f) : verts(v), fit(f) {
    cells.reserve(v.size() * 2);
    for (size_t i = 0; i < v.size(); i++) cells.emplace(at(v[i]), int(i));
  }
  Cell at(const V& p) const { return {whole(std::round(p.x / fit)), whole(std::round(p.y / fit)), whole(std::round(p.z / fit))}; }
  int add(const V& p) {
    static const int step[3] = {0, -1, 1};
    const Cell c = at(p);
    for (int i : step) for (int j : step) for (int k : step) {
      auto f = cells.find({c.x + i, c.y + j, c.z + k});
      if (f != cells.end() && dist(verts[f->second], p) < fit) return f->second;
    }
    int n = int(verts.size());
    cells[c] = n;
    verts.push_back(p);
    return n;
  }
};

Loop clean(const Loop& l) {
  Loop o;
  for (size_t i = 0; i < l.size(); i++) if (l[i] != l[i ? i - 1 : l.size() - 1]) o.push_back(l[i]);
  return o;
}

// Is a point inside the shape as it was, and outside what was taken away before?
struct Known {
  struct Seen { V a, b, c; double way; };
  V lo, hi, u, v, ray;
  double cell;
  std::vector<Seen> all;
  std::vector<int> wide;
  std::unordered_map<Cell, std::vector<int>, MixCell> seen;
  std::vector<std::vector<Plane>> gone;

  void add(const V& a, const V& b, const V& c) {
    Seen s = {flat(a), flat(b), flat(c), 0};
    s.way = ((s.b.x - s.a.x) * (s.c.y - s.a.y)) - ((s.c.x - s.a.x) * (s.b.y - s.a.y));
    if (s.way == 0) return;
    int id = int(all.size());
    all.push_back(s);
    int64_t i0 = at(std::min({s.a.x, s.b.x, s.c.x})), i1 = at(std::max({s.a.x, s.b.x, s.c.x}));
    int64_t j0 = at(std::min({s.a.y, s.b.y, s.c.y})), j1 = at(std::max({s.a.y, s.b.y, s.c.y}));
    if (double(i1 - i0 + 1) * double(j1 - j0 + 1) > 200) { wide.push_back(id); return; }
    for (int64_t i = i0; i <= i1; i++) for (int64_t j = j0; j <= j1; j++) seen[{i, j, 0}].push_back(id);
  }
  V flat(const V& p) const { return {dot(p, u), dot(p, v), dot(p, ray)}; }
  int64_t at(double x) const { return whole(std::floor(x / cell)); }
  static bool left(const V& a, const V& b, double u, double v) {
    if (order(a, b) > 0) return !left(b, a, u, v);
    return ((b.x - a.x) * (v - a.y)) - ((b.y - a.y) * (u - a.x)) > 0;
  }
  bool inside(const V& p) const {
    if (!std::isfinite(p.x) || !std::isfinite(p.y) || !std::isfinite(p.z)) throw std::runtime_error("point");
    if (p.x < lo.x || p.y < lo.y || p.z < lo.z || p.x > hi.x || p.y > hi.y || p.z > hi.z) return false;
    const V q = flat(p);
    int k = 0;
    auto count = [&](const std::vector<int>& list) {
      for (int id : list) {
        const Seen& t = all[id];
        bool ab = left(t.a, t.b, q.x, q.y);
        if (ab != left(t.b, t.c, q.x, q.y) || ab != left(t.c, t.a, q.x, q.y) || ab != (t.way > 0)) continue;
        double x = ((t.b.x - q.x) * (t.c.y - q.y)) - ((t.c.x - q.x) * (t.b.y - q.y));
        double y = ((t.c.x - q.x) * (t.a.y - q.y)) - ((t.a.x - q.x) * (t.c.y - q.y));
        double far = ((t.a.z * x) + (t.b.z * y) + (t.c.z * (t.way - x - y))) / t.way;
        if (far > q.z) k += t.way > 0 ? 1 : -1;
      }
    };
    count(wide);
    auto f = seen.find({at(q.x), at(q.y), 0});
    if (f != seen.end()) count(f->second);
    if (k <= 0) return false;
    for (const auto& h : gone) {
      bool in = true;
      for (const Plane& pl : h) if (!(dot(pl.n, p) < pl.d)) { in = false; break; }
      if (in) return false;
    }
    return true;
  }
};

// Cuts a piece in two. false: one of the halves is nothing.
bool halves(const Pts& pts, const std::vector<double>& s, Pts& up, Pts& low, const double near) {
  up.clear(); low.clear();
  size_t n = pts.size();
  for (size_t i = 0; i < n; i++) {
    size_t j = i ? i - 1 : n - 1;
    double a = s[j], b = s[i];
    if ((a > near && b < -near) || (a < -near && b > near)) {
      V c = order(pts[j], pts[i]) > 0 ? lerp(pts[i], pts[j], b / (b - a)) : lerp(pts[j], pts[i], a / (a - b));
      up.push_back(c); low.push_back(c);
    }
    if (b >= -near) up.push_back(pts[i]);
    if (b <= near) low.push_back(pts[i]);
  }
  auto good = [](const Pts& l) { return l.size() > 2 && len(area_vector(l)) > 1e-11; };
  return good(up) && good(low);
}

struct Group { V n; Loops loops; bool whole; };

// Points on the side of another face become corners there too.
void share_points(const Pts& verts, std::vector<Group>& groups, const std::vector<int>& which, const double fit) {
  std::vector<int> ord = which;
  std::stable_sort(ord.begin(), ord.end(), [&](int a, int b) { return verts[a].x < verts[b].x; });
  std::vector<double> xs;
  for (int i : ord) xs.push_back(verts[i].x);
  ByPair<Loop> memo;
  auto between = [&](int a, int b) -> const Loop& {
    int lo = a < b ? a : b, hi = a < b ? b : a;
    auto got = memo.find(pair(lo, hi));
    if (got != memo.end()) return got->second;
    const V p = verts[lo], h = verts[hi], d = h - p;
    double l = len(d);
    const V u = d / l;
    size_t from = std::lower_bound(xs.begin(), xs.end(), std::min(p.x, h.x) - fit) - xs.begin();
    double to = std::max(p.x, h.x) + fit, y0 = std::min(p.y, h.y), y1 = std::max(p.y, h.y), z0 = std::min(p.z, h.z), z1 = std::max(p.z, h.z);
    std::vector<std::pair<double, int>> on;
    for (; from < xs.size() && xs[from] <= to; from++) {
      int i = ord[from];
      const V& q = verts[i];
      if (i == lo || i == hi || q.y < y0 - fit || q.y > y1 + fit || q.z < z0 - fit || q.z > z1 + fit) continue;
      double t = dot(u, q - p);
      if (t > 0 && t < l && len(q - p - (u * t)) < fit) on.push_back({t, i});
    }
    std::sort(on.begin(), on.end());
    Loop r;
    for (auto& o : on) r.push_back(o.second);
    return memo.emplace(pair(lo, hi), std::move(r)).first->second;
  };
  for (Group& g : groups) for (Loop& l : g.loops) {
    Loop o;
    for (size_t i = 0; i < l.size(); i++) {
      int a = l[i ? i - 1 : l.size() - 1], b = l[i];
      o.push_back(a);
      const Loop& m = between(a, b);
      if (a < b) o.insert(o.end(), m.begin(), m.end()); else o.insert(o.end(), m.rbegin(), m.rend());
    }
    l.swap(o);
  }
}

struct Reader {
  const double* d; int64_t dn; const int32_t* i; int64_t in;
  double num() { if (dn-- <= 0) throw std::runtime_error("short"); return *d++; }
  int whole() { if (in-- <= 0) throw std::runtime_error("short"); return *i++; }
  int count() { int n = whole(); if (n < 0 || n > in + dn) throw std::runtime_error("count"); return n; }
  int index(size_t size) { int n = whole(); if (n < 0 || size_t(n) >= size) throw std::runtime_error("index"); return n; }
  V point() { double x = num(), y = num(), z = num(); return {x, y, z}; }
  Pts points(int n) { Pts p; p.reserve(n); while (n-- > 0) p.push_back(point()); return p; }
  std::vector<Plane> planes() { std::vector<Plane> l; int n = count(); while (n-- > 0) { V v = point(); l.push_back({v, num()}); } return l; }
};

void put(const V& p, std::vector<double>& od) { od.push_back(p.x); od.push_back(p.y); od.push_back(p.z); }
void write(const std::vector<Group>& groups, std::vector<double>& od, std::vector<int32_t>& oi) {
  oi.push_back(int32_t(groups.size()));
  for (const Group& g : groups) {
    put(g.n, od);
    oi.push_back(g.whole); oi.push_back(int32_t(g.loops.size()));
    for (const Loop& l : g.loops) { oi.push_back(int32_t(l.size())); oi.insert(oi.end(), l.begin(), l.end()); }
  }
}

// Runs a step. out: [doubles, how many, ints, how many]. Gives 1, or 0 when Ruby has to do it.
typedef void (*Step)(Reader&, std::vector<double>&, std::vector<int32_t>&);
int32_t run(Step step, const double* d, int64_t dn, const int32_t* i, int64_t in, int64_t* out) {
  out[0] = out[1] = out[2] = out[3] = 0;
  try {
    Reader r = {d, dn, i, in};
    std::vector<double> od;
    std::vector<int32_t> oi;
    step(r, od, oi);
    double* a = static_cast<double*>(std::malloc(od.size() * sizeof(double) + 8));
    int32_t* b = static_cast<int32_t*>(std::malloc(oi.size() * sizeof(int32_t) + 8));
    if (!a || !b) { std::free(a); std::free(b); return 0; }
    if (!od.empty()) std::memcpy(a, od.data(), od.size() * sizeof(double));
    if (!oi.empty()) std::memcpy(b, oi.data(), oi.size() * sizeof(int32_t));
    out[0] = reinterpret_cast<int64_t>(a); out[1] = int64_t(od.size());
    out[2] = reinterpret_cast<int64_t>(b); out[3] = int64_t(oi.size());
    return 1;
  } catch (...) { return 0; }
}

}  // namespace
