// Step 2 of reading pages with a LightOnOCR model: write the text.
//
//   lightonocr_decode MODEL.gguf OUT_DIR REPETITION_PENALTY PAGE.f32...
//
// The next PAGE.draft tokens are offered to the model in one go, and each one is kept
// only if it is the model's own first choice. The draft therefore changes the speed and
// not the text. It is found again after a difference by matching the latest tokens.
#include "llama.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <unordered_set>
#include <vector>

using Clock = std::chrono::steady_clock;
using Tokens = std::vector<llama_token>;

constexpr int kPagesAtOnce = 3;
constexpr int kMaxDraft = 16;      // draft tokens offered in one step
constexpr int kMaxTokens = 4096;   // a page that reaches this is repeating itself
constexpr int kMaxPrompt = 2400;
constexpr int kContext = 6400;     // per page
constexpr int kThreads = 4;

struct Page {
    bool active = false;
    std::string name;
    Tokens output, draft, offered;
    std::unordered_set<llama_token> seen;
    int position = 0;     // next free position in the context
    int draft_at = 0;     // where the latest token is expected in the draft
    int accepted = 4;     // draft tokens kept in the last step
    int first_logit = 0;
    int steps = 0;
    Clock::time_point start;
};

template <typename T>
std::vector<T> read_file(const std::string & path) {
    std::ifstream in(path, std::ios::binary | std::ios::ate);
    if (!in) return {};
    std::vector<T> data(in.tellg() / sizeof(T));
    in.seekg(0);
    in.read(reinterpret_cast<char *>(data.data()), data.size() * sizeof(T));
    return data;
}

// Pick the draft tokens that probably come next.
void offer_draft(Page & page) {
    page.offered.clear();
    const int output_size = page.output.size(), draft_size = page.draft.size();
    int best_score = 0, best = -1;
    for (int at = 0; at < draft_size; at++) {
        int match = 0;
        while (match < 12 && match < output_size && match <= at &&
               page.draft[at - match] == page.output[output_size - 1 - match]) match++;
        const int distance = std::abs(at - page.draft_at);
        // Short matches count only close to the expected place.
        if (match == 0 || (match < 3 && distance > 3) || (match < 8 && distance > 250)) continue;
        const int score = match * 20 - std::min(distance, 100) + 100;
        if (score > best_score) { best_score = score; best = at; }
    }
    if (best >= 0) page.draft_at = best;  // otherwise assume one token was misread
    const int limit = std::min(kMaxDraft, 2 * page.accepted + 3);
    for (int at = page.draft_at + 1; at < draft_size && (int) page.offered.size() < limit; at++)
        page.offered.push_back(page.draft[at]);
}

int main(int argc, char ** argv) {
    if (argc < 5) { fprintf(stderr, "usage: MODEL.gguf OUT_DIR PENALTY PAGE.f32...\n"); return 1; }
    const std::string out_dir = argv[2];
    const float penalty = atof(argv[3]);
    const std::vector<std::string> files(argv + 4, argv + argc);

    llama_log_set([](ggml_log_level level, const char * text, void *) {
        if (level == GGML_LOG_LEVEL_ERROR) fputs(text, stderr); }, nullptr);
    llama_backend_init();
    llama_model * model = llama_model_load_from_file(argv[1], llama_model_default_params());
    if (!model) return 1;
    auto settings = llama_context_default_params();
    settings.n_ctx = kPagesAtOnce * kContext;
    settings.n_seq_max = kPagesAtOnce;
    settings.n_batch = kMaxPrompt;
    // Twice as fast without it on the test machine, which has no graphics card.
    settings.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED;
    settings.n_threads = settings.n_threads_batch = kThreads;
    llama_context * context = llama_init_from_model(model, settings);
    if (!context) return 1;
    const llama_vocab * vocab = llama_model_get_vocab(model);
    llama_memory_t memory = llama_get_memory(context);
    const int width = llama_model_n_embd(model), vocab_size = llama_vocab_n_tokens(vocab);
    llama_batch prompt = llama_batch_init(kMaxPrompt, width, 1);
    llama_batch batch = llama_batch_init(kPagesAtOnce * (kMaxDraft + 1), 0, 1);
    std::vector<Page> pages(kPagesAtOnce);

    auto best_token = [&](const Page & page, float * logits) -> llama_token {
        if (penalty != 1)
            for (llama_token t : page.seen) logits[t] = logits[t] > 0 ? logits[t] / penalty : logits[t] * penalty;
        return std::max_element(logits, logits + vocab_size) - logits;
    };
    auto finish = [&](int slot, bool stopped) {
        Page & page = pages[slot];
        std::string text;
        char piece[256];
        for (llama_token t : page.output) {
            const int size = llama_token_to_piece(vocab, t, piece, sizeof piece, 0, false);
            if (size > 0) text.append(piece, size);
        }
        std::ofstream(out_dir + "/" + page.name + ".txt") << text;
        // Pages overlap in time, so these seconds must not be added up.
        printf("{\"id\": \"%s\", \"tokens\": %zu, \"steps\": %d, \"stopped\": %s, \"seconds\": %.1f}\n",
               page.name.c_str(), page.output.size(), page.steps, stopped ? "true" : "false",
               std::chrono::duration<double>(Clock::now() - page.start).count());
        fflush(stdout);
        page.active = false;
        llama_memory_seq_rm(memory, slot, -1, -1);
    };
    // Add one token. Returns false when the page is finished.
    auto append = [&](int slot, llama_token token) {
        Page & page = pages[slot];
        if (llama_vocab_is_eog(vocab, token)) { finish(slot, true); return false; }
        page.output.push_back(token);
        page.seen.insert(token);
        if ((int) page.output.size() >= kMaxTokens) { finish(slot, false); return false; }
        return true;
    };
    auto fill = [](llama_batch & target, int at, int slot, int position, bool logits) {
        target.pos[at] = position;
        target.n_seq_id[at] = 1;
        target.seq_id[at][0] = slot;
        target.logits[at] = logits;
    };

    size_t next = 0;
    while (true) {
        for (int slot = 0; slot < kPagesAtOnce; slot++) {
            while (!pages[slot].active && next < files.size()) {
                const std::string path = files[next++], stem = path.substr(0, path.rfind('.'));
                Page & page = pages[slot] = Page();
                page.active = true;
                page.start = Clock::now();
                page.name = stem.substr(stem.rfind('/') + 1);
                page.draft = read_file<llama_token>(stem + ".draft");
                const auto input = read_file<float>(path);
                const int size = input.size() / width;
                if (size == 0 || size > kMaxPrompt) { fprintf(stderr, "bad input %s\n", path.c_str()); return 1; }
                std::copy(input.begin(), input.end(), prompt.embd);
                prompt.n_tokens = size;
                for (int i = 0; i < size; i++) fill(prompt, i, slot, i, i == size - 1);
                if (llama_decode(context, prompt)) return 1;
                page.position = size;
                append(slot, best_token(page, llama_get_logits_ith(context, size - 1)));
            }
        }

        int count = 0;
        for (int slot = 0; slot < kPagesAtOnce; slot++) {
            Page & page = pages[slot];
            if (!page.active) continue;
            offer_draft(page);
            page.first_logit = count;
            page.steps++;
            int position = page.position;
            batch.token[count] = page.output.back();
            fill(batch, count++, slot, position++, true);
            for (llama_token t : page.offered) {
                batch.token[count] = t;
                fill(batch, count++, slot, position++, true);
            }
        }
        if (count == 0) break;
        batch.n_tokens = count;
        if (llama_decode(context, batch)) return 1;

        for (int slot = 0; slot < kPagesAtOnce; slot++) {
            Page & page = pages[slot];
            if (!page.active) continue;
            for (size_t i = 0;; i++) {
                const llama_token token = best_token(page, llama_get_logits_ith(context, page.first_logit + i));
                page.position++;
                page.draft_at++;
                if (!append(slot, token)) break;
                if (i >= page.offered.size() || page.offered[i] != token) {
                    page.accepted = i;
                    llama_memory_seq_rm(memory, slot, page.position, -1);  // drop refused tokens
                    break;
                }
            }
        }
    }
}
