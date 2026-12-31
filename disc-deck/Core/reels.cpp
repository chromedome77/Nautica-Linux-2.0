#include "reels.h"
#include <algorithm>
#include <cmath>
float reelRadius(Reels r, float share) { return std::sqrt(r.empty*r.empty+(r.full*r.full-r.empty*r.empty)*std::clamp(share, 0.f, 1.f)); }
Strand reelStrand(Reels r, float radius, int side) { // the common tangent on the outer side
    float dx = side*(r.hubX-r.rollerX), dy = r.hubY-r.rollerY, d = std::hypot(dx, dy), n = std::atan2(dy, dx)-side*std::acos(std::clamp((r.rollerR-radius)/d, -1.f, 1.f));
    return {r.rollerR*std::cos(n), r.rollerR*std::sin(n), n*57.2957795f+(side > 0 ? 0 : -180), std::sqrt(d*d-(radius-r.rollerR)*(radius-r.rollerR))/r.strand}; }
