// The inner loop of line_model.cpp. It is built more than once, for different processors.
#pragma once

// How many channels and columns are worked out together: as many sums as fit in the processor's registers. They come in
// pairs of vectors.
#if defined(__x86_64__) || defined(_M_X64)
constexpr int kVector = 8, kColumns = 6;
#elif defined(__aarch64__)
constexpr int kVector = 4, kColumns = 8;
#else
constexpr int kVector = 4, kColumns = 4;
#endif
constexpr int kLanes = 2 * kVector;

// For kColumns places, adds up all inputs times their weights, for kLanes channels.
void line_sums(const float* in, const float* weights, int count, float* out);
void line_sums_avx2(const float* in, const float* weights, int count, float* out);
