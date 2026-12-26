#include "line_model.h"

#include "line_sums.h"
#include "simddetect.h"

#include <algorithm>
#include <cmath>
#include <vector>

namespace {

struct Step {
  bool sum = false, each = false, positive = false;
  int from = 0, second = 0;
  int rows = 1, columns = 1, step_down = 1, step_right = 1, edge_rows = 0, edge_columns = 0;
  // For sums unused. With [each]: tap, channel. Otherwise groups of kLanes channels out: group, input number, channel.
  std::vector<float> weights, biases;
};

// Rows, columns and channels, with the channels of a place next to each other.
struct Value {
  int height = 0, width = 0, channels = 0;
  std::vector<float> data;
  const float* at(int y, int x) const { return data.data() + (static_cast<size_t>(y) * width + x) * channels; }
  float* at(int y, int x) { return data.data() + (static_cast<size_t>(y) * width + x) * channels; }
};

struct Shape {
  int height, channels;
};

struct Model {
  std::vector<Shape> shapes;
  std::vector<Step> steps;
};

// The fastest version for this processor.
const auto multiply = [] {
#if defined(__x86_64__) || defined(_M_X64)
  if (tesseract::SIMDDetect::IsAVX2Available() && tesseract::SIMDDetect::IsFMAAvailable()) return line_sums_avx2;
#endif
  return line_sums;
}();

int size_after(int size, int edge, int filter, int step) { return (size + 2 * edge - filter) / step + 1; }

void filter_each(const Step& step, const Value& in, Value* out) {
  const int channels = in.channels;
  for (int y = 0; y < out->height; y++) {
    for (int x = 0; x < out->width; x++) {
      float* to = out->at(y, x);
      std::copy(step.biases.begin(), step.biases.end(), to);
      const float* weights = step.weights.data();
      for (int row = 0; row < step.rows; row++) {
        const int from_y = y * step.step_down - step.edge_rows + row;
        for (int column = 0; column < step.columns; column++, weights += channels) {
          const int from_x = x * step.step_right - step.edge_columns + column;
          if (from_y < 0 || from_y >= in.height || from_x < 0 || from_x >= in.width) continue;
          const float* from = in.at(from_y, from_x);
          for (int c = 0; c < channels; c++) to[c] += from[c] * weights[c];
        }
      }
    }
  }
}

void filter(const Step& step, const Value& in, Value* out) {
  const int inputs = step.rows * step.columns * in.channels;
  std::vector<float> patch(static_cast<size_t>(inputs) * kColumns);
  float sums[kColumns * kLanes];
  for (int y = 0; y < out->height; y++) {
    for (int x = 0; x < out->width; x += kColumns) {
      const int together = std::min(kColumns, out->width - x);
      // Everything outside the picture counts as 0.
      std::fill(patch.begin(), patch.end(), 0.0f);
      for (int n = 0; n < together; n++) {
        float* to = patch.data() + n;
        for (int row = 0; row < step.rows; row++) {
          const int from_y = y * step.step_down - step.edge_rows + row;
          for (int column = 0; column < step.columns; column++, to += in.channels * kColumns) {
            const int from_x = (x + n) * step.step_right - step.edge_columns + column;
            if (from_y < 0 || from_y >= in.height || from_x < 0 || from_x >= in.width) continue;
            const float* from = in.at(from_y, from_x);
            for (int c = 0; c < in.channels; c++) to[c * kColumns] = from[c];
          }
        }
      }
      const float* weights = step.weights.data();
      for (int first = 0; first < out->channels; first += kLanes, weights += static_cast<size_t>(inputs) * kLanes) {
        multiply(patch.data(), weights, inputs, sums);
        const int lanes = std::min(kLanes, out->channels - first);
        for (int n = 0; n < together; n++) {
          float* to = out->at(y, x + n) + first;
          for (int lane = 0; lane < lanes; lane++) to[lane] = sums[n * kLanes + lane] + step.biases[first + lane];
        }
      }
    }
  }
}

}  // namespace

PF_OCR_API void* pf_model_new(int32_t height) {
  if (height < 1 || height > 256) return nullptr;
  auto* model = new Model;
  model->shapes.push_back({height, 1});
  return model;
}

PF_OCR_API int32_t pf_model_filter(void* handle, int32_t from, int32_t channels, int32_t inputs, int32_t rows,
                                   int32_t columns, int32_t step_down, int32_t step_right, int32_t edge_rows,
                                   int32_t edge_columns, int32_t each, int32_t positive, const float* weights, const float* biases) {
  auto* model = static_cast<Model*>(handle);
  if (from < 0 || from >= static_cast<int32_t>(model->shapes.size())) return -1;
  const Shape in = model->shapes[from];
  if (channels < 1 || channels > 4096 || rows < 1 || rows > 64 || columns < 1 || columns > 64 || step_down < 1 ||
      step_right < 1 || edge_rows < 0 || edge_rows >= rows || edge_columns < 0 || edge_columns >= columns ||
      in.height + 2 * edge_rows < rows || (each && channels != in.channels) ||
      inputs != (each ? 1 : in.channels)) {
    return -1;
  }
  Step step;
  step.each = each != 0;
  step.positive = positive != 0;
  step.from = from;
  step.rows = rows;
  step.columns = columns;
  step.step_down = step_down;
  step.step_right = step_right;
  step.edge_rows = edge_rows;
  step.edge_columns = edge_columns;
  step.biases.assign(biases, biases + channels);
  const int taps = rows * columns;
  if (each) {
    step.weights.resize(static_cast<size_t>(taps) * channels);
    for (int c = 0; c < channels; c++) {
      for (int tap = 0; tap < taps; tap++) step.weights[static_cast<size_t>(tap) * channels + c] = *weights++;
    }
  } else {
    const size_t count = static_cast<size_t>(taps) * in.channels;
    step.weights.assign((channels + kLanes - 1) / kLanes * kLanes * count, 0.0f);
    for (int out = 0; out < channels; out++) {
      float* group = step.weights.data() + out / kLanes * kLanes * count;
      for (int c = 0; c < in.channels; c++) {
        for (int tap = 0; tap < taps; tap++) {
          group[(static_cast<size_t>(tap) * in.channels + c) * kLanes + out % kLanes] = *weights++;
        }
      }
    }
  }
  model->steps.push_back(std::move(step));
  model->shapes.push_back({size_after(in.height, edge_rows, rows, step_down), channels});
  return static_cast<int32_t>(model->shapes.size()) - 1;
}

PF_OCR_API int32_t pf_model_sum(void* handle, int32_t first, int32_t second, int32_t positive) {
  auto* model = static_cast<Model*>(handle);
  const auto count = static_cast<int32_t>(model->shapes.size());
  if (first < 0 || first >= count || second < 0 || second >= count) return -1;
  const Shape a = model->shapes[first], b = model->shapes[second];
  if (a.height != b.height || a.channels != b.channels) return -1;
  Step step;
  step.sum = true;
  step.positive = positive != 0;
  step.from = first;
  step.second = second;
  model->steps.push_back(std::move(step));
  model->shapes.push_back(a);
  return count;
}

PF_OCR_API int32_t pf_model_read(const void* handle, const float* picture, int32_t width, int32_t* best,
                                 float* certainty, int32_t room) {
  const auto* model = static_cast<const Model*>(handle);
  if (width < 1 || width > 20000 || model->steps.empty() || model->shapes.back().height != 1) return -1;
  // The step after which each value is no longer needed.
  std::vector<size_t> last(model->shapes.size(), 0);
  for (size_t i = 0; i < model->steps.size(); i++) {
    last[model->steps[i].from] = i;
    if (model->steps[i].sum) last[model->steps[i].second] = i;
  }
  std::vector<Value> values(model->shapes.size());
  values[0].height = model->shapes[0].height;
  values[0].width = width;
  values[0].channels = 1;
  values[0].data.assign(picture, picture + static_cast<size_t>(width) * values[0].height);
  for (size_t i = 0; i < model->steps.size(); i++) {
    const Step& step = model->steps[i];
    const Value& in = values[step.from];
    Value& out = values[i + 1];
    out.height = model->shapes[i + 1].height;
    out.channels = model->shapes[i + 1].channels;
    out.width = step.sum ? in.width : size_after(in.width, step.edge_columns, step.columns, step.step_right);
    if (out.width < 1 || in.width + 2 * step.edge_columns < step.columns) return -1;
    out.data.resize(static_cast<size_t>(out.height) * out.width * out.channels);
    if (step.sum) {
      const Value& second = values[step.second];
      if (second.data.size() != out.data.size()) return -1;
      for (size_t n = 0; n < out.data.size(); n++) out.data[n] = in.data[n] + second.data[n];
    } else if (step.each) {
      filter_each(step, in, &out);
    } else {
      filter(step, in, &out);
    }
    if (step.positive) {
      for (float& number : out.data) number = number > 0 ? number : 0;
    }
    for (int used : {step.from, step.sum ? step.second : step.from}) {
      if (last[used] == i) std::vector<float>().swap(values[used].data);
    }
  }
  const Value& scores = values.back();
  if (scores.width > room) return -1;
  for (int x = 0; x < scores.width; x++) {
    const float* column = scores.at(0, x);
    const float* top = std::max_element(column, column + scores.channels);
    best[x] = static_cast<int32_t>(top - column);
    float sum = 0;
    for (int c = 0; c < scores.channels; c++) sum += std::exp(column[c] - *top);
    certainty[x] = 1 / sum;
  }
  return scores.width;
}

PF_OCR_API void pf_model_close(void* model) { delete static_cast<Model*>(model); }
