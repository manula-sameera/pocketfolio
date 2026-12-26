// Runs a small network that reads one line of print. lib/ocr/line_model.dart calls it.
//
// It knows only what such a network needs: convolutions and sums, each with or without cutting off values below 0.
// That keeps the app small, because a general library for networks adds many megabytes.
#pragma once

#include <stdint.h>

#include "pocketfolio_ocr.h"

// A network without steps. [height] is that of every picture it gets. Value 0 is the picture, with one channel.
PF_OCR_API void* pf_model_new(int32_t height);

// Adds a convolution of value [from] and returns the number of its result, or -1 if it does not fit.
//
// [weights] has the order: channel out, channel in, row, column. With [each] every channel has a filter of its own, so
// there is one channel in. [inputs] is the number of channels in, to check that the weights fit the value. [biases] has
// one number for each channel out. Both are copied.
PF_OCR_API int32_t pf_model_filter(void* model, int32_t from, int32_t channels, int32_t inputs, int32_t rows,
                                   int32_t columns, int32_t step_down, int32_t step_right, int32_t edge_rows,
                                   int32_t edge_columns, int32_t each, int32_t positive, const float* weights, const float* biases);

// Adds the sum of two values and returns the number of its result, or -1 if they differ in size.
PF_OCR_API int32_t pf_model_sum(void* model, int32_t first, int32_t second, int32_t positive);

// Reads a picture of [width] columns, with 0 for black and 1 for paper. The last value must have one row.
//
// Writes the best channel of each column to [best], and how sure it is, from 0 to 1, to [certainty]. Both have room for
// [room] columns. Returns their number, or -1.
// Several threads may use one model at the same time.
PF_OCR_API int32_t pf_model_read(const void* model, const float* picture, int32_t width, int32_t* best,
                                 float* certainty, int32_t room);

PF_OCR_API void pf_model_close(void* model);
