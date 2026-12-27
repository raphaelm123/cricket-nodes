// The slow parts of comparing and measuring parts (PartsList::Kind in cricket/geom/parts_list.rb), compiled.
// Build with compiled/build.bat.
#include "shared.h"

namespace {

inline double len2(const V& a) { return (a.x * a.x) + (a.y * a.y) + (a.z * a.z); }

struct Axes { V x, y, z; };
Axes frame(const V& p, const V& q) {
  Axes f;
  f.x = unit(p);
  f.z = unit(cross(f.x, q));
  if (len2(f.z) < 1e-18) f.z = unit(cross(unit(f.x), std::fabs(unit(f.x).z) < 0.9 ? V{0, 0, 1} : V{1, 0, 0}));
  f.y = cross(f.z, f.x);
  return f;
}
Axes from_normal(const V& normal) {
  const V n = len2(normal) < 1e-18 ? V{0, 0, 1} : unit(normal);
  const V x = std::fabs(n.z) > 0.999 ? unit(V{1, 0, 0} - (n * n.x)) : unit(cross({0, 0, 1}, n));
  return frame(x, cross(n, x));
}

Pts finite(Reader& in) {
  Pts p = in.points(in.count());
  for (const V& q : p) if (!std::isfinite(q.x) || !std::isfinite(q.y) || !std::isfinite(q.z)) throw std::runtime_error("point");
  return p;
}

// Kind#fits: which two corners of the other shape the two guides lie on. Nothing when the shapes differ.
void fits(Reader& in, std::vector<double>&, std::vector<int32_t>& oi) {
  const Pts mine = finite(in), other = finite(in);
  const int a = in.index(mine.size()), b = in.whole();
  if (b >= int(mine.size())) throw std::runtime_error("index");
  const double side = in.whole() < 0 ? -1.0 : 1.0, tol = in.num();
  if (!(tol > 0)) throw std::runtime_error("tolerance");
  const double s = tol * 4, t = tol * 2, t2 = t * t;
  auto at = [&](double x) { return whole(std::floor(x / s)); };
  std::unordered_map<Cell, std::vector<V>, MixCell> table;
  for (const V& p : other) table[{at(p.x), at(p.y), at(p.z)}].push_back(p);
  auto like = [&](double r) { std::vector<int> l; for (size_t i = 0; i < other.size(); i++) if (std::fabs(len(other[i]) - r) <= tol) l.push_back(int(i)); return l; };
  const double ra = len(mine[a]), rb = b < 0 ? 0 : len(mine[b]);
  const Axes from = b < 0 ? from_normal(mine[a]) : frame(mine[a], mine[b]);
  const std::vector<int> first = like(ra), second = b < 0 ? std::vector<int>{-1} : like(rb);
  const double want = b < 0 ? 0 : dot(mine[a], mine[b]), slack = tol * (ra + rb + tol) * 2;
  Pts local;
  for (const V& p : mine) local.push_back({dot(p, from.x), dot(p, from.y), dot(p, from.z) * side});
  auto hit = [&](const V& q) {
    const Cell lo = {at(q.x - t), at(q.y - t), at(q.z - t)}, hi = {at(q.x + t), at(q.y + t), at(q.z + t)};
    for (int64_t x = lo.x; x <= hi.x; x++) for (int64_t y = lo.y; y <= hi.y; y++) for (int64_t z = lo.z; z <= hi.z; z++) {
      auto f = table.find({x, y, z});
      if (f != table.end()) for (const V& p : f->second) if (len2(p - q) <= t2) return true;
    }
    return false;
  };
  auto lies = [&](const Axes& to) {
    for (const V& l : local) if (!hit((to.x * l.x) + (to.y * l.y) + (to.z * l.z))) return false;
    return true;
  };
  int tries = 0;
  for (int i : first) for (int j : second) {
    if (i == j || (j >= 0 && std::fabs(dot(other[i], other[j]) - want) > slack)) continue;
    const Axes to = j < 0 ? from_normal(other[i]) : frame(other[i], other[j]);
    if (lies(to)) { oi.push_back(i); oi.push_back(j); return; }
    if (++tries <= 4000) continue;
    // A ball or the like. A copy has its corners in the same order, so that is looked at last; otherwise they count as different.
    if (a < int(other.size()) && b < int(other.size()) && lies(b < 0 ? from_normal(other[a]) : frame(other[a], other[b]))) { oi.push_back(a); oi.push_back(b); }
    return;
  }
}

// Float#round(9), as Ruby has it.
double round9(double x) {
  if (x == 0) return 0;
  int e;
  std::frexp(x, &e);
  if (9 >= 17 - (e > 0 ? e / 4 : e / 3 - 1)) return x;
  if (9 < -(e > 0 ? e / 3 + 1 : e / 4)) return 0;
  const double s = 1e9;
  double f = std::round(x * s);
  if (x > 0) { if ((f + 0.5) / s <= x) f += 1; } else { if ((f - 0.5) / s >= x) f -= 1; }
  return f / s;
}

typedef std::pair<double, double> Flat;

// Fabrication.hull_2d
std::vector<Flat> hull(std::vector<Flat> p) {
  std::stable_sort(p.begin(), p.end());
  p.erase(std::unique(p.begin(), p.end()), p.end());
  if (p.size() < 3) return p;
  auto half = [](auto from, auto to) {
    std::vector<Flat> h;
    for (; from != to; ++from) {
      while (h.size() > 1) {
        const Flat &a = h[h.size() - 2], &b = h.back();
        if (!(((b.first - a.first) * (from->second - a.second)) - ((b.second - a.second) * (from->first - a.first)) <= 0)) break;
        h.pop_back();
      }
      h.push_back(*from);
    }
    h.pop_back();
    return h;
  };
  std::vector<Flat> r = half(p.begin(), p.end()), back = half(p.rbegin(), p.rend());
  r.insert(r.end(), back.begin(), back.end());
  return r;
}

// For each direction: how low and high the corners lie along it, and their outline seen from there.
void outlines(Reader& in, std::vector<double>& od, std::vector<int32_t>& oi) {
  const Pts pts = finite(in), ways = finite(in);
  if (pts.empty()) throw std::runtime_error("empty");
  for (const V& z : ways) {
    const Axes f = from_normal(z);
    double low = dot(pts[0], z), high = low;
    std::vector<Flat> flat;
    flat.reserve(pts.size());
    for (const V& p : pts) {
      const double d = dot(p, z);
      low = std::min(low, d); high = std::max(high, d);
      flat.push_back({round9(dot(p, f.x)), round9(dot(p, f.y))});
    }
    const std::vector<Flat> rim = hull(std::move(flat));
    od.push_back(low); od.push_back(high);
    oi.push_back(int32_t(rim.size()));
    for (const Flat& p : rim) { od.push_back(p.first); od.push_back(p.second); }
  }
}

}  // namespace

API int32_t cricket_fits(const double* d, int64_t dn, const int32_t* i, int64_t in, int64_t* out) { return run(fits, d, dn, i, in, out); }
API int32_t cricket_outlines(const double* d, int64_t dn, const int32_t* i, int64_t in, int64_t* out) { return run(outlines, d, dn, i, in, out); }
