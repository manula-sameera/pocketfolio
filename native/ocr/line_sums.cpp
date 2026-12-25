#include "line_sums.h"

#include <cstring>

#ifndef LINE_SUMS
#define LINE_SUMS line_sums
#endif

#if defined(__GNUC__) || defined(__clang__)
typedef float Vector __attribute__((vector_size(kVector * sizeof(float)), aligned(4)));
void LINE_SUMS(const float* in, const float* weights, int count, float* out) {
  // Compilers keep single variables in registers, but often not a table of them.
  Vector a0{}, a1{}, b0{}, b1{}, c0{}, c1{}, d0{}, d1{}, e0{}, e1{}, f0{}, f1{}, g0{}, g1{}, h0{}, h1{};
  for (int i = 0; i < count; i++, in += kColumns, weights += kLanes) {
    const Vector w0 = reinterpret_cast<const Vector*>(weights)[0], w1 = reinterpret_cast<const Vector*>(weights)[1];
    a0 += w0 * in[0], a1 += w1 * in[0];
    b0 += w0 * in[1], b1 += w1 * in[1];
    c0 += w0 * in[2], c1 += w1 * in[2];
    d0 += w0 * in[3], d1 += w1 * in[3];
    if constexpr (kColumns > 4) {
      e0 += w0 * in[4], e1 += w1 * in[4];
      f0 += w0 * in[5], f1 += w1 * in[5];
    }
    if constexpr (kColumns > 6) {
      g0 += w0 * in[6], g1 += w1 * in[6];
      h0 += w0 * in[7], h1 += w1 * in[7];
    }
  }
  const Vector sums[] = {a0, a1, b0, b1, c0, c1, d0, d1, e0, e1, f0, f1, g0, g1, h0, h1};
  std::memcpy(out, sums, kColumns * kLanes * sizeof(float));
}
#else
void LINE_SUMS(const float* in, const float* weights, int count, float* out) {
  float sums[kColumns][kLanes] = {};
  for (int i = 0; i < count; i++, in += kColumns, weights += kLanes) {
    for (int x = 0; x < kColumns; x++) {
      for (int lane = 0; lane < kLanes; lane++) sums[x][lane] += in[x] * weights[lane];
    }
  }
  std::memcpy(out, sums, sizeof(sums));
}
#endif
