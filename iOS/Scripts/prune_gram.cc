// Host-only tool to inspect, prune, and self-test librime-octagram .gram files.
// Used by iOS/Scripts/build-pinyin-data.sh.
//
// Usage:
//   prune_gram inspect <input.gram>
//   prune_gram prune <input.gram> <output.gram> --stratified-mb <MB>
//   prune_gram prune <input.gram> <output.gram> --target-mb <MB>
//   prune_gram prune <input.gram> <output.gram> --min-value <int>
//   prune_gram prune <input.gram> <output.gram> --max-entries <N>
//   prune_gram verify <input.gram> <ctx1> <word1> [<ctx2> <word2> ...]
//
// Uses Darts::DoubleArray directly (header-only from librime/include/darts.h)
// and writes the exact Rime::Grammar/1.0 binary format expected by GramDb::Load.
#include <darts.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <utility>
#include <vector>

namespace {

constexpr char kGrammarFormat[] = "Rime::Grammar/1.0";
constexpr char kGrammarFormatPrefix[] = "Rime::Grammar/";
constexpr size_t kFormatMaxLength = 32;
constexpr double kValueScale = 10000.0;
constexpr int kMaxResults = 8;
constexpr size_t kHeaderAlignedSize = 64;

struct Metadata {
  char format[kFormatMaxLength];
  uint32_t db_checksum;
  uint32_t double_array_size;
  int32_t double_array_offset;  // relative to &this->double_array_offset
};

static_assert(sizeof(Metadata) == 44, "Unexpected Metadata size");

struct MappedGram {
  int fd = -1;
  size_t file_size = 0;
  const uint8_t* data = nullptr;
  const Metadata* meta = nullptr;
  const Darts::Details::DoubleArrayUnit* units = nullptr;
  size_t array_size = 0;
  Darts::DoubleArray trie;

  ~MappedGram() {
    if (data && data != MAP_FAILED) munmap(const_cast<uint8_t*>(data), file_size);
    if (fd >= 0) close(fd);
  }

  bool Open(const char* path) {
    fd = open(path, O_RDONLY);
    if (fd < 0) {
      perror(path);
      return false;
    }
    struct stat st{};
    if (fstat(fd, &st) != 0 || st.st_size < static_cast<off_t>(sizeof(Metadata))) {
      fprintf(stderr, "invalid gram file size: %s\n", path);
      return false;
    }
    file_size = static_cast<size_t>(st.st_size);
    void* p = mmap(nullptr, file_size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (p == MAP_FAILED) {
      perror("mmap");
      return false;
    }
    data = static_cast<const uint8_t*>(p);
    meta = reinterpret_cast<const Metadata*>(data);
    if (std::strncmp(meta->format, kGrammarFormatPrefix, std::strlen(kGrammarFormatPrefix)) != 0) {
      fprintf(stderr, "invalid gram format header: %.32s\n", meta->format);
      return false;
    }
    if (meta->double_array_offset == 0) {
      fprintf(stderr, "null double array offset\n");
      return false;
    }
    const uint8_t* arr_base =
        reinterpret_cast<const uint8_t*>(&meta->double_array_offset) + meta->double_array_offset;
    if (arr_base < data || arr_base > data + file_size) {
      fprintf(stderr, "double array offset out of bounds\n");
      return false;
    }
    array_size = meta->double_array_size;
    size_t needed = array_size * sizeof(Darts::Details::DoubleArrayUnit);
    if (static_cast<size_t>((data + file_size) - arr_base) < needed) {
      fprintf(stderr, "double array truncated (%zu needed, %zu available)\n",
              needed, static_cast<size_t>((data + file_size) - arr_base));
      return false;
    }
    units = reinterpret_cast<const Darts::Details::DoubleArrayUnit*>(arr_base);
    trie.set_array(units, array_size);
    return true;
  }
};

// Same encoding as librime-octagram/src/gram_encoding.cc
std::string Encode(const std::string& utf8_str) {
  std::string out;
  out.reserve(utf8_str.size() * 2);
  const uint8_t* p = reinterpret_cast<const uint8_t*>(utf8_str.data());
  const uint8_t* end = p + utf8_str.size();
  while (p < end) {
    uint32_t u = 0;
    uint8_t b0 = *p++;
    if (b0 < 0x80) {
      u = b0;
    } else if ((b0 & 0xE0) == 0xC0 && p < end) {
      u = ((b0 & 0x1F) << 6) | (*p++ & 0x3F);
    } else if ((b0 & 0xF0) == 0xE0 && p + 1 < end) {
      u = ((b0 & 0x0F) << 12) | ((p[0] & 0x3F) << 6) | (p[1] & 0x3F);
      p += 2;
    } else if ((b0 & 0xF8) == 0xF0 && p + 2 < end) {
      u = ((b0 & 0x07) << 18) | ((p[0] & 0x3F) << 12) | ((p[1] & 0x3F) << 6) | (p[2] & 0x3F);
      p += 3;
    } else {
      continue;
    }
    if (u < 0x80) {
      out.push_back(u == 0 ? static_cast<char>(0xE0) : static_cast<char>(u));
    } else if (u >= 0x4000 && u < 0xA000) {
      if ((u & 0xFF) == 0) {
        out.push_back(static_cast<char>(0xE1));
        out.push_back(static_cast<char>((u >> 8) + 0x40));
      } else {
        out.push_back(static_cast<char>((u >> 8) + 0x40));
        out.push_back(static_cast<char>(u & 0xFF));
      }
    } else {
      int bits = 32;
      while (bits > 0 && (u & 0xFE000000U) == 0) {
        bits -= 7;
        u <<= 7;
      }
      int bytes = (bits + 6) / 7;
      out.push_back(static_cast<char>(0xE0 | bytes));
      while (bytes > 0) {
        --bytes;
        out.push_back(static_cast<char>(((u >> 25) & 0x7F) | 0x80));
        u <<= 7;
      }
    }
  }
  return out;
}

// Lossless DFS traversal of Darts-clone DoubleArray (keys contain no 0x00 bytes).
struct Entry {
  std::string key;
  int value;
};

int EncodedUnicodeLen(const std::string& enc) {
  int cnt = 0;
  const uint8_t* p = reinterpret_cast<const uint8_t*>(enc.data());
  const uint8_t* end = p + enc.size();
  while (p < end) {
    uint8_t b = *p;
    p += ((b & 0x80) == 0 ? 1 : (b & 0xF0) == 0xE0 ? (b & 0x0F) + 1 : 2);
    ++cnt;
  }
  return cnt;
}

bool IsRearKey(const std::string& enc) {
  return !enc.empty() && enc.back() == '$';
}

struct Frame {
  uint32_t node;
  uint16_t next_byte;  // 1..255
};

void ExtractAll(const MappedGram& gram, std::vector<Entry>* out) {
  const auto* units = gram.units;
  const size_t array_size = gram.array_size;
  std::string cur;
  cur.reserve(64);
  std::vector<Frame> stack;
  stack.reserve(64);

  auto push_node = [&](uint32_t node) {
    const auto u = units[node];
    if (u.has_leaf()) {
      uint32_t leaf = node ^ u.offset();
      if (leaf < array_size) {
        out->push_back({cur, units[leaf].value()});
      }
    }
    stack.push_back({node, 1});
  };

  push_node(0);
  while (!stack.empty()) {
    Frame& f = stack.back();
    const uint32_t base = f.node ^ units[f.node].offset();
    bool descended = false;
    while (f.next_byte <= 255) {
      uint32_t b = f.next_byte++;
      uint32_t child = base ^ b;
      if (child < array_size && units[child].label() == b) {
        cur.push_back(static_cast<char>(b));
        push_node(child);
        descended = true;
        break;
      }
    }
    if (!descended) {
      stack.pop_back();
      if (!cur.empty()) cur.pop_back();
    }
  }
}

bool WriteGram(const char* out_path, const std::vector<Entry>& entries_sorted, size_t* out_bytes) {
  if (entries_sorted.empty()) {
    fprintf(stderr, "no entries to write\n");
    return false;
  }
  std::vector<const char*> keys;
  std::vector<int> values;
  keys.reserve(entries_sorted.size());
  values.reserve(entries_sorted.size());
  for (const auto& e : entries_sorted) {
    keys.push_back(e.key.c_str());
    values.push_back(e.value);
  }
  Darts::DoubleArray trie;
  if (trie.build(keys.size(), keys.data(), nullptr, values.data()) != 0) {
    fprintf(stderr, "Darts::DoubleArray::build failed\n");
    return false;
  }
  const size_t array_size = trie.size();
  const size_t image_size = trie.total_size();
  const size_t total_size = kHeaderAlignedSize + image_size;

  FILE* f = fopen(out_path, "wb");
  if (!f) {
    perror(out_path);
    return false;
  }
  uint8_t header[kHeaderAlignedSize];
  std::memset(header, 0, sizeof(header));
  Metadata* meta = reinterpret_cast<Metadata*>(header);
  std::strncpy(meta->format, kGrammarFormat, std::strlen(kGrammarFormat));
  meta->db_checksum = 0;
  meta->double_array_size = static_cast<uint32_t>(array_size);
  meta->double_array_offset =
      static_cast<int32_t>(kHeaderAlignedSize - offsetof(Metadata, double_array_offset));

  bool ok = fwrite(header, 1, sizeof(header), f) == sizeof(header) &&
            fwrite(trie.array(), 1, image_size, f) == image_size;
  if (fclose(f) != 0) ok = false;
  if (!ok) {
    fprintf(stderr, "failed writing %s\n", out_path);
    return false;
  }
  if (out_bytes) *out_bytes = total_size;
  return true;
}

int CmdVerify(const char* path, int argc, char** argv) {
  MappedGram gram;
  if (!gram.Open(path)) return 1;
  printf("loaded %s: %.2f MB, %zu units\n",
         path, gram.file_size / (1024.0 * 1024.0), gram.array_size);
  for (int i = 0; i + 1 < argc; i += 2) {
    std::string ctx = Encode(argv[i]);
    std::string word = Encode(argv[i + 1]);
    size_t node_pos = 0, key_pos = 0;
    gram.trie.traverse(ctx.c_str(), node_pos, key_pos);
    Darts::DoubleArray::result_pair_type matches[kMaxResults];
    size_t n = 0;
    if (key_pos == ctx.size()) {
      n = gram.trie.commonPrefixSearch(word.c_str(), matches, kMaxResults, 0, node_pos);
    }
    printf("lookup(%s + %s): %zu match(es)", argv[i], argv[i + 1], n);
    for (size_t k = 0; k < n; ++k) {
      printf(" [len=%zu val=%d score=%.4f]", matches[k].length, matches[k].value,
             matches[k].value / kValueScale);
    }
    putchar('\n');
  }
  return 0;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc < 3) {
    fprintf(stderr,
            "usage:\n"
            "  %s inspect <input.gram>\n"
            "  %s prune <input.gram> <output.gram> --stratified-mb <MB> | --target-mb <MB> | --min-value <int> | --max-entries <N>\n"
            "  %s verify <input.gram> <ctx1> <word1> [...]\n",
            argv[0], argv[0], argv[0]);
    return 2;
  }
  const std::string cmd = argv[1];
  if (cmd == "verify") {
    return CmdVerify(argv[2], argc - 3, argv + 3);
  }
  if (cmd == "inspect") {
    MappedGram gram;
    if (!gram.Open(argv[2])) return 1;
    std::vector<Entry> all;
    all.reserve(gram.array_size / 3);
    ExtractAll(gram, &all);
    std::vector<int> vals;
    vals.reserve(all.size());
    size_t rear = 0;
    for (const auto& e : all) {
      vals.push_back(e.value);
      if (!e.key.empty() && e.key.back() == '$') ++rear;
    }
    std::sort(vals.begin(), vals.end());
    printf("file: %.2f MB, units: %zu, entries: %zu (%.2f bytes/entry), rear($): %zu\n",
           gram.file_size / (1024.0 * 1024.0), gram.array_size, all.size(),
           all.empty() ? 0.0 : double(gram.file_size) / all.size(), rear);
    if (!vals.empty()) {
      auto pct = [&](double p) {
        size_t idx = std::min(vals.size() - 1, static_cast<size_t>(vals.size() * p));
        return vals[idx];
      };
      printf("value percentiles: min=%d p10=%d p25=%d p50=%d p75=%d p90=%d p95=%d p99=%d max=%d\n",
             vals.front(), pct(0.10), pct(0.25), pct(0.50), pct(0.75), pct(0.90), pct(0.95),
             pct(0.99), vals.back());
    }
    return 0;
  }
  if (cmd == "prune") {
    if (argc < 6) {
      fprintf(stderr, "missing prune arguments\n");
      return 2;
    }
    const char* in_path = argv[2];
    const char* out_path = argv[3];
    const std::string mode = argv[4];
    const double arg = std::atof(argv[5]);

    MappedGram gram;
    if (!gram.Open(in_path)) return 1;
    std::vector<Entry> all;
    all.reserve(gram.array_size / 3);
    ExtractAll(gram, &all);
    printf("extracted %zu entries from %s (%.2f MB)\n",
           all.size(), in_path, gram.file_size / (1024.0 * 1024.0));

    std::vector<Entry> kept;
    if (mode == "--min-value") {
      int min_v = static_cast<int>(arg);
      for (auto& e : all) {
        if (e.value >= min_v) kept.push_back(std::move(e));
      }
      std::sort(kept.begin(), kept.end(),
                [](const Entry& a, const Entry& b) { return a.key < b.key; });
      size_t bytes = 0;
      if (!WriteGram(out_path, kept, &bytes)) return 1;
      printf("pruned (min_value >= %d): %zu entries -> %.2f MB\n",
             min_v, kept.size(), bytes / (1024.0 * 1024.0));
      return 0;
    }

    if (mode == "--stratified-mb") {
      // Wanxiang LTS .gram encodes n-gram length into separate score bands, and has ~8.7M
      // length-5 entries flat-scored at 223327 that would crowd out length-2/3/4 collocations
      // under a naive global top-N sort. Partition by encoded Unicode length instead:
      //   - Keep 100% of rear ($) markers and 100% of length-2 bigrams.
      //   - Keep length-5 entries only if strictly above the flat 223327 floor.
      //   - Distribute the remaining budget: 18% len=3, 79% len=4, 3% len>=6.
      std::vector<size_t> fixed_idx, len3, len4, len6;
      for (size_t i = 0; i < all.size(); ++i) {
        if (IsRearKey(all[i].key)) {
          fixed_idx.push_back(i);
          continue;
        }
        int l = EncodedUnicodeLen(all[i].key);
        if (l <= 2) {
          fixed_idx.push_back(i);
        } else if (l == 3) {
          len3.push_back(i);
        } else if (l == 4) {
          len4.push_back(i);
        } else if (l == 5) {
          if (all[i].value > 223327) fixed_idx.push_back(i);
        } else {
          len6.push_back(i);
        }
      }
      auto by_val_desc = [&](size_t a, size_t b) {
        if (all[a].value != all[b].value) return all[a].value > all[b].value;
        return all[a].key < all[b].key;
      };
      std::sort(len3.begin(), len3.end(), by_val_desc);
      std::sort(len4.begin(), len4.end(), by_val_desc);
      std::sort(len6.begin(), len6.end(), by_val_desc);

      const double target_bytes = arg * 1024.0 * 1024.0;
      double bytes_per_entry = 6.9;  // conservative initial estimate for pruned DAWG
      size_t total_budget = static_cast<size_t>(target_bytes / bytes_per_entry);
      for (int iter = 0; iter < 5; ++iter) {
        size_t rem = total_budget > fixed_idx.size() ? total_budget - fixed_idx.size() : 0;
        size_t take3 = std::min(len3.size(), static_cast<size_t>(rem * 0.18));
        size_t take6 = std::min(len6.size(), static_cast<size_t>(rem * 0.03));
        size_t take4 = std::min(len4.size(), rem > take3 + take6 ? rem - take3 - take6 : 0);

        kept.clear();
        kept.reserve(fixed_idx.size() + take3 + take4 + take6);
        for (size_t idx : fixed_idx) kept.push_back(all[idx]);
        for (size_t i = 0; i < take3; ++i) kept.push_back(all[len3[i]]);
        for (size_t i = 0; i < take4; ++i) kept.push_back(all[len4[i]]);
        for (size_t i = 0; i < take6; ++i) kept.push_back(all[len6[i]]);
        std::sort(kept.begin(), kept.end(),
                  [](const Entry& a, const Entry& b) { return a.key < b.key; });

        size_t bytes = 0;
        if (!WriteGram(out_path, kept, &bytes)) return 1;
        double mb = bytes / (1024.0 * 1024.0);
        int min3 = take3 ? all[len3[take3 - 1]].value : 0;
        int min4 = take4 ? all[len4[take4 - 1]].value : 0;
        int min6 = take6 ? all[len6[take6 - 1]].value : 0;
        printf("pass %d: fixed=%zu len3=%zu(>=%d) len4=%zu(>=%d) len6+=%zu(>=%d) total=%zu -> %.2f MB (%.2f B/entry)\n",
               iter + 1, fixed_idx.size(), take3, min3, take4, min4, take6, min6,
               kept.size(), mb, double(bytes) / kept.size());
        if (std::fabs(mb - arg) <= 0.75) return 0;
        double ratio = target_bytes / static_cast<double>(bytes);
        size_t next_budget = static_cast<size_t>(kept.size() * ratio);
        if (next_budget == kept.size()) break;
        total_budget = next_budget;
      }
      return 0;
    }

    // Sort indices by descending value so we can pick top-N cleanly.
    std::vector<size_t> order(all.size());
    for (size_t i = 0; i < order.size(); ++i) order[i] = i;
    std::sort(order.begin(), order.end(), [&](size_t a, size_t b) {
      if (all[a].value != all[b].value) return all[a].value > all[b].value;
      return all[a].key < all[b].key;
    });

    size_t target_n = 0;
    if (mode == "--max-entries") {
      target_n = std::min(all.size(), static_cast<size_t>(arg));
    } else if (mode == "--target-mb") {
      const double target_bytes = arg * 1024.0 * 1024.0;
      double bytes_per_entry = static_cast<double>(gram.file_size) / std::max<size_t>(1, all.size());
      target_n = std::min(all.size(), static_cast<size_t>(target_bytes / bytes_per_entry));
      for (int iter = 0; iter < 5; ++iter) {
        kept.clear();
        kept.reserve(target_n);
        for (size_t i = 0; i < target_n; ++i) kept.push_back(all[order[i]]);
        std::sort(kept.begin(), kept.end(),
                  [](const Entry& a, const Entry& b) { return a.key < b.key; });
        size_t bytes = 0;
        if (!WriteGram(out_path, kept, &bytes)) return 1;
        double mb = bytes / (1024.0 * 1024.0);
        int min_v = kept.empty() ? 0 : all[order[target_n - 1]].value;
        printf("pass %d: top %zu entries (min_value=%d) -> %.2f MB (%.2f B/entry)\n",
               iter + 1, target_n, min_v, mb, double(bytes) / target_n);
        if (std::fabs(mb - arg) <= 0.75 || target_n == all.size()) {
          return 0;
        }
        double ratio = target_bytes / static_cast<double>(bytes);
        size_t next_n = std::min(all.size(), static_cast<size_t>(target_n * ratio));
        if (next_n == target_n) break;
        target_n = next_n;
      }
      return 0;
    } else {
      fprintf(stderr, "unknown mode: %s\n", mode.c_str());
      return 2;
    }

    kept.reserve(target_n);
    for (size_t i = 0; i < target_n; ++i) kept.push_back(all[order[i]]);
    std::sort(kept.begin(), kept.end(),
              [](const Entry& a, const Entry& b) { return a.key < b.key; });
    size_t bytes = 0;
    if (!WriteGram(out_path, kept, &bytes)) return 1;
    int min_v = kept.empty() ? 0 : all[order[target_n - 1]].value;
    printf("pruned (top %zu, min_value=%d): -> %.2f MB\n",
           target_n, min_v, bytes / (1024.0 * 1024.0));
    return 0;
  }
  fprintf(stderr, "unknown command: %s\n", cmd.c_str());
  return 2;
}
