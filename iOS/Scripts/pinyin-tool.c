// Host-only verification helper for iOS/Scripts/build-pinyin-data.sh and android/scripts/check-librime.sh.
// Leaves RimeTraits.modules NULL so statically merged octagram plugin loads automatically.
//
// Commands:
//   pinyin-tool check <data> <user> <check.tsv> <schema>
//   pinyin-tool cases <data> <user> <variants.tsv>
//   pinyin-tool features <data> <user>
//   pinyin-tool touch <data> <user> <check.tsv> <EnglishMix.swift> <part> <p>
//   pinyin-tool dump <data> <user> <schema> <input> [limit]
#include <rime_api.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// Stated pass thresholds (percent of check TSV lines).
#define MIN_TOP1 75.0
#define MIN_TOP5 90.0

static RimeApi* rime;
static RimeSessionId session;

static double now_ms(void) {
  return clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e6;
}

static int by_double(const void* a, const void* b) {
  double d = *(const double*)a - *(const double*)b;
  return d < 0 ? -1 : d > 0;
}

static void start(const char* data, const char* user) {
  static char prebuilt[4096], staging[4096];
  snprintf(prebuilt, sizeof prebuilt, "%s/build", data);
  snprintf(staging, sizeof staging, "%s/build", user);
  RIME_STRUCT(RimeTraits, traits);
  traits.shared_data_dir = data;
  traits.prebuilt_data_dir = prebuilt;
  traits.user_data_dir = user;
  traits.staging_dir = staging;
  // Leave modules NULL so kDefaultModules (including merged "octagram") loads.
  traits.distribution_name = "Typeball";
  traits.distribution_code_name = "typeball";
  traits.distribution_version = "2";
  traits.app_name = "rime.typeball";
  traits.min_log_level = 2;
  traits.log_dir = "";
  rime = rime_get_api();
  rime->setup(&traits);
  rime->initialize(&traits);
  session = rime->create_session();
  if (!session) {
    fprintf(stderr, "cannot start a session from %s\n", data);
    exit(1);
  }
}

static void use(const char* schema) {
  RimeConfig config = {0};
  const char* id = NULL;
  if (rime->schema_open(schema, &config)) id = rime->config_get_cstring(&config, "schema/schema_id");
  if (!id || strcmp(id, schema) || !rime->select_schema(session, schema)) {
    fprintf(stderr, "cannot load the schema %s\n", schema);
    exit(1);
  }
  rime->config_close(&config);
}

static int rank_in(const char* input, const char* expected, int max_n, char* first, size_t size) {
  int found = -1, i = 0;
  rime->clear_composition(session);
  for (const char* c = input; *c; ++c) rime->process_key(session, *c, 0);
  first[0] = 0;
  RimeCandidateListIterator it = {0};
  if (!rime->candidate_list_begin(session, &it)) return found;
  for (; i < max_n && found < 0 && rime->candidate_list_next(&it); ++i) {
    if (i == 0) snprintf(first, size, "%s", it.candidate.text);
    if (!strcmp(it.candidate.text, expected)) found = i;
  }
  rime->candidate_list_end(&it);
  return found;
}

static const char* LONG_INPUTS[] = {
    "jintiantianqizhenhaowomenyiqiqugongyuansanbuba",
    "rengongzhinengzhengzaigaibianwomendeshenghuofangshi",
    "qingbazhefenwenjianfageiwomingtianxiawukaihuiyaoyong",
    "zhonghuarenmingongheguoshiyigeweidadeguojia",
    "wozuotianwanshangzaijiakandianyingkandaoshierdiancaishuijiao",
    "xianzaideshoujizhifufeichangfangbianchumenbuyongdaiqianbao",
    "woxianzaiyijingzaihuijiadelushangle",
};

static int cmd_check(const char* path, const char* schema) {
  use(schema);
  FILE* f = fopen(path, "r");
  if (!f) { perror(path); return 1; }
  char line[512], first[256];
  int total = 0, top1 = 0, top5 = 0;
  while (fgets(line, sizeof line, f)) {
    line[strcspn(line, "\r\n")] = 0;
    char* expected = strchr(line, '\t');
    if (line[0] == '#' || !expected) continue;
    *expected++ = 0;
    int r = rank_in(line, expected, 5, first, sizeof first);
    ++total;
    top1 += r == 0;
    top5 += r >= 0;
    if (r != 0)
      printf("  miss %s: expected %s, got %s (%s)\n", line, expected, first,
             r < 0 ? "not in top 5" : "in top 5");
  }
  fclose(f);
  if (!total) { fprintf(stderr, "no check lines in %s\n", path); return 1; }

  static double ms[4096];
  int n = 0;
  for (int pass = 0; pass < 5; ++pass) {
    for (size_t i = 0; i < sizeof LONG_INPUTS / sizeof *LONG_INPUTS; ++i) {
      rime->clear_composition(session);
      for (const char* c = LONG_INPUTS[i]; *c && n < 4096; ++c) {
        double t = now_ms();
        rime->process_key(session, *c, 0);
        RIME_STRUCT(RimeContext, context);
        if (rime->get_context(session, &context)) {
          if (pass == 0 && !c[1])
            printf("  preedit: %s -> %s\n", context.composition.preedit,
                   context.menu.num_candidates ? context.menu.candidates[0].text : "");
          rime->free_context(&context);
        }
        ms[n++] = now_ms() - t;
      }
    }
  }
  qsort(ms, n, sizeof *ms, by_double);

  double p1 = 100.0 * top1 / total, p5 = 100.0 * top5 / total;
  printf("top-1 %d/%d = %.1f%% (min %.0f%%), top-5 %d/%d = %.1f%% (min %.0f%%)\n",
         top1, total, p1, MIN_TOP1, top5, total, p5, MIN_TOP5);
  printf("keystroke latency (%d keys): p50 %.2f ms, p95 %.2f ms, max %.2f ms\n",
         n, ms[n / 2], ms[n * 95 / 100], ms[n - 1]);
  return p1 < MIN_TOP1 || p5 < MIN_TOP5;
}

static int cmd_cases(const char* path) {
  FILE* f = fopen(path, "r");
  if (!f) { perror(path); return 1; }
  char line[512], first[256], schema[64], input[128], expected[128];
  int total = 0, failed = 0, worst;
  while (fgets(line, sizeof line, f)) {
    if (line[0] == '#' || sscanf(line, "%63s %127s %127s %d", schema, input, expected, &worst) != 4)
      continue;
    use(schema);
    rime->set_option(session, "emoji", 1);
    int r = rank_in(input, expected, worst, first, sizeof first);
    ++total;
    if (r < 0 || r >= worst) {
      ++failed;
      printf("  FAIL %s %s: expected %s within %d, got first %s (pos %d)\n",
             schema, input, expected, worst, first, r + 1);
    }
  }
  fclose(f);
  printf("cases: %d/%d passed\n", total - failed, total);
  return failed || !total;
}

static int has_candidate(const char* input, const char* target, int limit, char* first, size_t fsize,
                         char* comment, size_t csize) {
  int found = -1, i = 0;
  rime->clear_composition(session);
  for (const char* c = input; *c; ++c) rime->process_key(session, *c, 0);
  if (first) first[0] = 0;
  if (comment) comment[0] = 0;
  RimeCandidateListIterator it = {0};
  if (!rime->candidate_list_begin(session, &it)) return -1;
  for (; i < limit && rime->candidate_list_next(&it); ++i) {
    if (i == 0) {
      if (first) snprintf(first, fsize, "%s", it.candidate.text);
      if (comment) snprintf(comment, csize, "%s", it.candidate.comment ? it.candidate.comment : "");
    }
    if (found < 0 && target && !strcmp(it.candidate.text, target)) found = i;
  }
  rime->candidate_list_end(&it);
  return found;
}

static int has_emoji_candidate(const char* input, int limit, char* sample, size_t ssize) {
  rime->clear_composition(session);
  for (const char* c = input; *c; ++c) rime->process_key(session, *c, 0);
  RimeCandidateListIterator it = {0};
  if (!rime->candidate_list_begin(session, &it)) return 0;
  int found = 0;
  for (int i = 0; i < limit && rime->candidate_list_next(&it); ++i) {
    const unsigned char* s = (const unsigned char*)it.candidate.text;
    for (int k = 0; s[k]; ++k) {
      // 4-byte UTF-8 (emoji blocks U+1F000+) or miscellaneous symbols (E2 98-9F xx)
      if (s[k] >= 0xF0 || (s[k] == 0xE2 && s[k + 1] >= 0x98 && s[k + 1] <= 0x9F)) {
        if (sample) snprintf(sample, ssize, "%s (pos %d)", it.candidate.text, i + 1);
        found = 1;
        break;
      }
    }
    if (found) break;
  }
  rime->candidate_list_end(&it);
  return found;
}

static int schema_has_traditionalization(const char* schema) {
  RimeConfig config = {0};
  int found = 0;
  if (rime->schema_open(schema, &config)) {
    RimeConfigIterator it = {0};
    if (rime->config_begin_map(&it, &config, "traditionalization")) {
      found = 1;
      rime->config_end(&it);
    }
    if (!found && rime->config_begin_list(&it, &config, "switches")) {
      while (rime->config_next(&it)) {
        char key[128];
        snprintf(key, sizeof key, "%s/name", it.path);
        const char* name = rime->config_get_cstring(&config, key);
        if (name && !strcmp(name, "traditionalization")) found = 1;
      }
      rime->config_end(&it);
    }
    rime->config_close(&config);
  }
  return found;
}

static int cmd_features(void) {
  int failed = 0;
  char first[256], comment[256], sample[256];

  // 1. Emoji switch: on -> original word stays #1 and emoji follows; off -> no emoji
  use("clothtype_pinyin");
  rime->set_option(session, "emoji", 1);
  int e_on = has_emoji_candidate("kaixin", 10, sample, sizeof sample);
  has_candidate("kaixin", "开心", 5, first, sizeof first, comment, sizeof comment);
  printf("emoji=1 kaixin: first='%s' comment='%s' emoji='%s'\n", first, comment, e_on ? sample : "NONE");
  if (!e_on || strcmp(first, "开心") != 0 || comment[0] != 0) ++failed;

  rime->set_option(session, "emoji", 0);
  int e_off = has_emoji_candidate("kaixin", 10, sample, sizeof sample);
  printf("emoji=0 kaixin: emoji='%s'\n", e_off ? sample : "NONE");
  if (e_off) ++failed;

  rime->set_option(session, "emoji", 1);
  int h_on = has_emoji_candidate("haha", 10, sample, sizeof sample);
  has_candidate("haha", "哈哈", 5, first, sizeof first, comment, sizeof comment);
  printf("emoji=1 haha:   first='%s' emoji='%s'\n", first, h_on ? sample : "NONE");
  if (!h_on || strcmp(first, "哈哈") != 0) ++failed;

  rime->set_option(session, "emoji", 0);
  int h_off = has_emoji_candidate("haha", 10, sample, sizeof sample);
  printf("emoji=0 haha:   emoji='%s'\n", h_off ? sample : "NONE");
  if (h_off) ++failed;

  // 2. Verify no traditionalization config/switch exists
  int has_trad = schema_has_traditionalization("clothtype_pinyin");
  printf("no traditionalization in clothtype_pinyin: %s\n", has_trad ? "FAIL" : "OK");
  if (has_trad) ++failed;

  // 3. Nine-key comment preservation with emoji=1
  use("clothtype_t9");
  rime->set_option(session, "emoji", 1);
  has_candidate("64426", "你好", 5, first, sizeof first, comment, sizeof comment);
  printf("t9 emoji=1 64426: first='%s' comment='%s'\n", first, comment);
  if (comment[0] == 0) ++failed;

  // 4. All 4 double-pinyin layouts (including zero-initials)
  struct { const char* schema; const char* input; const char* expected; } sp[] = {
      {"clothtype_sp_xiaohe", "nihc", "你好"},
      {"clothtype_sp_xiaohe", "vsgo", "中国"},
      {"clothtype_sp_xiaohe", "bwjk", "北京"},
      {"clothtype_sp_xiaohe", "ai", "爱"},
      {"clothtype_sp_xiaohe", "er", "二"},
      {"clothtype_sp_zrm", "nihk", "你好"},
      {"clothtype_sp_zrm", "vsgo", "中国"},
      {"clothtype_sp_zrm", "bzjy", "北京"},
      {"clothtype_sp_zrm", "ai", "爱"},
      {"clothtype_sp_zrm", "er", "二"},
      {"clothtype_sp_ms", "nihk", "你好"},
      {"clothtype_sp_ms", "vsgo", "中国"},
      {"clothtype_sp_ms", "bzj;", "北京"},
      {"clothtype_sp_ms", "ol", "爱"},
      {"clothtype_sp_ms", "or", "二"},
      {"clothtype_sp_sogou", "nihk", "你好"},
      {"clothtype_sp_sogou", "vsgo", "中国"},
      {"clothtype_sp_sogou", "bzj;", "北京"},
      {"clothtype_sp_sogou", "ol", "爱"},
      {"clothtype_sp_sogou", "or", "二"},
  };
  for (size_t i = 0; i < sizeof sp / sizeof *sp; ++i) {
    use(sp[i].schema);
    rime->set_option(session, "emoji", 0);
    int r = has_candidate(sp[i].input, sp[i].expected, 5, first, sizeof first, comment, sizeof comment);
    printf("sp %s %s -> first='%s' expected='%s' (pos=%d)\n",
           sp[i].schema, sp[i].input, first, sp[i].expected, r + 1);
    if (r < 0) ++failed;
  }

  // 5. Fuzzy f/h and r/l (exact matches stay ahead; fuzzy match appears right after)
  struct { const char* schema; const char* input; const char* expected; int max_pos; } fz[] = {
      {"clothtype_pinyin_f", "feiji", "飞机", 1},
      {"clothtype_pinyin_f", "heiji", "飞机", 5},
      {"clothtype_pinyin_f", "hunan", "湖南", 1},
      {"clothtype_pinyin_f", "funan", "湖南", 8},
      {"clothtype_pinyin_r", "ren", "人", 1},
      {"clothtype_pinyin_r", "len", "人", 5},
      {"clothtype_pinyin_r", "laoshi", "老师", 2},
      {"clothtype_pinyin_r", "raoshi", "老师", 5},
  };
  for (size_t i = 0; i < sizeof fz / sizeof *fz; ++i) {
    use(fz[i].schema);
    rime->set_option(session, "emoji", 0);
    int r = has_candidate(fz[i].input, fz[i].expected, fz[i].max_pos, first, sizeof first, comment, sizeof comment);
    printf("fuzzy %s %s -> first='%s' expected='%s' (pos=%d, max=%d)\n",
           fz[i].schema, fz[i].input, first, fz[i].expected, r + 1, fz[i].max_pos);
    if (r < 0 || r >= fz[i].max_pos) ++failed;
  }

  // 6. Rare name characters beyond 8105 (must be typeable within top 100)
  use("clothtype_pinyin");
  rime->set_option(session, "emoji", 0);
  struct { const char* py; const char* ch; } rare[] = {
      {"zhe", "喆"}, {"yu", "彧"}, {"min", "旻"}, {"chong", "翀"}, {"sheng", "昇"},
  };
  for (size_t i = 0; i < sizeof rare / sizeof *rare; ++i) {
    int r = has_candidate(rare[i].py, rare[i].ch, 100, first, sizeof first, comment, sizeof comment);
    printf("rare %s -> %s (pos=%d)\n", rare[i].py, rare[i].ch, r + 1);
    if (r < 0) ++failed;
  }

  // 7. Adjacent vowel-swap typo rules (correct spelling wins, swapped spelling finds target)
  int r_gou = has_candidate("gou", "狗", 5, first, sizeof first, comment, sizeof comment);
  int r_goa = has_candidate("goa", "高", 5, first, sizeof first, comment, sizeof comment);
  printf("typo gou->狗 pos=%d (first='%s'), goa->高 pos=%d\n", r_gou + 1, first, r_goa + 1);
  if (r_gou < 0 || r_goa < 0) ++failed;

  // 8. All 384 schemas sanity load (6 x 32 x 2) and confirm no traditionalization
  const char* bases[] = {
      "clothtype_pinyin", "clothtype_t9",
      "clothtype_sp_xiaohe", "clothtype_sp_zrm", "clothtype_sp_ms", "clothtype_sp_sogou",
  };
  const char* letters = "znlfr";
  int loaded = 0, trad_found = 0;
  for (size_t bi = 0; bi < sizeof bases / sizeof *bases; ++bi) {
    for (int mask = 0; mask < 32; ++mask) {
      char fbuf[8]; int fi = 0;
      for (int b = 0; b < 5; ++b) if (mask & (1 << b)) fbuf[fi++] = letters[b];
      fbuf[fi] = 0;
      for (int priv = 0; priv < 2; ++priv) {
        char id[64];
        snprintf(id, sizeof id, "%s%s%s%s", bases[bi], fi ? "_" : "", fbuf, priv ? "_private" : "");
        use(id);
        if (schema_has_traditionalization(id)) ++trad_found;
        ++loaded;
      }
    }
  }
  printf("loaded all %d schemas cleanly (traditionalization found: %d)\n", loaded, trad_found);
  if (trad_found) ++failed;
  return failed;
}

static int cmd_dump(const char* schema, const char* input, int limit) {
  use(schema);
  rime->set_option(session, "emoji", 0);
  rime->clear_composition(session);
  for (const char* c = input; *c; ++c) rime->process_key(session, *c, 0);
  RimeCandidateListIterator it = {0};
  if (!rime->candidate_list_begin(session, &it)) { puts("(no candidates)"); return 0; }
  for (int i = 0; i < limit && rime->candidate_list_next(&it); ++i) {
    printf("%2d. %s [%s]\n", i + 1, it.candidate.text, it.candidate.comment ? it.candidate.comment : "");
  }
  rime->candidate_list_end(&it);
  return 0;
}

// ---- touch: R21 neighbour-key correction on synthetic mis-hits; mirrors PinyinEngine.corrections ----
#define MAXL 128
#define TEXT 192
#define SCANNED 10
#define SHOWN 16

static char SYL[600][8];
static int nsyl;

static void load_syllables(const char* swift) {
  static char src[65536];
  FILE* f = fopen(swift, "r");
  if (!f) { perror(swift); exit(1); }
  src[fread(src, 1, sizeof src - 1, f)] = 0;
  fclose(f);
  char* a = strstr(src, "syllables: Set<String> = Set(\"\"\"");
  char* b = a ? strstr(a = strstr(a, "\"\"\"") + 3, "\"\"\"") : NULL;
  if (!b) { fprintf(stderr, "no syllable table in %s\n", swift); exit(1); }
  *b = 0;
  for (char* t = strtok(a, " \r\n"); t && nsyl < 600; t = strtok(NULL, " \r\n"))
    snprintf(SYL[nsyl++], 8, "%s", t);
}

static int syllables_in(const char* s) {
  int n = strlen(s), best[MAXL + 1];
  best[0] = 0;
  for (int e = 1; e <= n; ++e) {
    best[e] = -1;
    for (int b = e > 6 ? e - 6 : 0; b < e; ++b) {
      if (best[b] < 0 || (best[e] >= 0 && best[e] <= best[b] + 1)) continue;
      for (int k = 0; k < nsyl; ++k)
        if ((int)strlen(SYL[k]) == e - b && !memcmp(SYL[k], s + b, e - b)) { best[e] = best[b] + 1; break; }
    }
  }
  return best[n];
}

static void retype(const char* letters) {
  rime->clear_composition(session);
  rime->set_input(session, letters);
}

static int candidates(char out[][TEXT], int limit) {
  RimeCandidateListIterator it = {0};
  int n = 0;
  if (!rime->candidate_list_from_index(session, &it, 0)) return 0;
  while (n < limit && rime->candidate_list_next(&it)) snprintf(out[n++], TEXT, "%s", it.candidate.text);
  rime->candidate_list_end(&it);
  return n;
}

static int converts_all(int i, const char* text) {
  int all = 0;
  rime->highlight_candidate(session, i);
  RIME_STRUCT(RimeContext, context);
  if (rime->get_context(session, &context)) {
    all = context.commit_text_preview && !strcmp(context.commit_text_preview, text);
    rime->free_context(&context);
  }
  return all;
}

static int whole(char skip[][TEXT], int nskip, char out[][TEXT], int limit) {
  char list[SCANNED][TEXT];
  int n = candidates(list, SCANNED), found = -1;
  for (int i = 0; i < n && found < limit && converts_all(i, list[i]); ++i) {
    if (found < 0) found = 0;
    int k = 0;
    while (k < nskip && strcmp(skip[k], list[i])) ++k;
    if (k == nskip) strcpy(out[found++], list[i]);
  }
  return found;
}

static int corrections(const char* typed, const char* nb, char items[2][TEXT], int* at, int* conversions) {
  if (strchr(typed, '\'') || syllables_in(typed) >= 0) return 0;
  int where[MAXL], count[MAXL], swaps = 0;
  char t[MAXL];
  for (int i = 0; typed[i]; ++i) {
    if (!nb[i]) continue;
    strcpy(t, typed);
    t[i] = nb[i];
    int k = syllables_in(t), j = swaps;
    if (k < 0) continue;
    for (++swaps; j > 0 && count[j - 1] >= k; --j) where[j] = where[j - 1], count[j] = count[j - 1];
    where[j] = i, count[j] = k;
  }
  if (!swaps) return 0;
  char orig[SCANNED][TEXT], list[2][2][TEXT];
  int len[2], lists = 0, n = 0;
  retype(typed);
  int originals = whole(NULL, 0, orig, SCANNED);
  if (originals < 0) originals = 0;
  for (int s = 0; originals < SCANNED && s < swaps && lists < 2; ++s) {
    strcpy(t, typed);
    t[where[s]] = nb[where[s]];
    retype(t);
    if (conversions) ++*conversions;
    if ((len[lists] = whole(orig, originals, list[lists], 2)) >= 0) ++lists;
  }
  retype(typed);
  for (int depth = 0; depth < 2; ++depth)
    for (int w = 0; w < lists; ++w)
      if (depth < len[w] && n < 2 && !(n && !strcmp(items[0], list[w][depth]))) strcpy(items[n++], list[w][depth]);
  *at = originals > 1 ? originals : 1;
  return n;
}

static int position(char orig[][TEXT], int norig, char items[2][TEXT], int n, int at, const char* expected) {
  int pos = 0;
  for (int i = 0; i <= norig; ++i) {
    if (i == (at < norig ? at : norig))
      for (int k = 0; k < n; ++k) {
        ++pos;
        if (!strcmp(items[k], expected)) return pos;
      }
    if (i == norig) break;
    if (i >= at && ((n > 0 && !strcmp(orig[i], items[0])) || (n > 1 && !strcmp(orig[i], items[1])))) continue;
    ++pos;
    if (!strcmp(orig[i], expected)) return pos;
  }
  return 0;
}

typedef struct { char input[MAXL], expected[TEXT]; } Line;
static Line lines[512];
static int nlines;

static void load_lines(const char* path) {
  FILE* f = fopen(path, "r");
  if (!f) { perror(path); exit(1); }
  char row[512];
  while (fgets(row, sizeof row, f) && nlines < 512) {
    row[strcspn(row, "\r\n")] = 0;
    char* tab = strchr(row, '\t');
    if (row[0] == '#' || !tab) continue;
    *tab++ = 0;
    snprintf(lines[nlines].input, MAXL, "%s", row);
    snprintf(lines[nlines++].expected, TEXT, "%s", tab);
  }
  fclose(f);
}

static const char* ROWS[] = {"qwertyuiop", "asdfghjkl", "zxcvbnm"};
static int sides(char c, char* out) {
  for (int r = 0; r < 3; ++r) {
    const char* p = c ? strchr(ROWS[r], c) : NULL;
    if (!p) continue;
    int n = 0;
    if (p > ROWS[r]) out[n++] = p[-1];
    if (p[1]) out[n++] = p[1];
    return n;
  }
  return 0;
}

static unsigned long long seed;
static unsigned rnd(void) {
  seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
  return (unsigned)(seed >> 16);
}
static char flag(char c, double p) {
  char s[2];
  int n = sides(c, s);
  unsigned a = rnd(), b = rnd();
  return n && a % 1000 < p * 1000 ? s[b % n] : 0;
}

#define PC(a, b) (100.0 * (a) / ((b) ? (b) : 1))

typedef struct { int total, top1[2], top5[2], inserts, right, pos[6]; } Stat;

static void score(Stat* s, const char* typed, const char* nb, const char* expected) {
  char items[2][TEXT], orig[SHOWN][TEXT];
  int at = 0, n = corrections(typed, nb, items, &at, NULL);
  retype(typed);
  int norig = candidates(orig, SHOWN);
  for (int after = 0; after < 2; ++after) {
    int r = position(orig, norig, items, after ? n : 0, at, expected);
    s->top1[after] += r == 1;
    s->top5[after] += r >= 1 && r <= 5;
    if (!after) continue;
    for (int k = 0; k < n; ++k)
      if (!strcmp(items[k], expected)) ++s->right, ++s->pos[r >= 1 && r <= 5 ? r - 1 : 5];
  }
  ++s->total;
  s->inserts += n > 0;
}

static void report(const char* title, const Stat* s) {
  printf("\n## %s: %d samples\n", title, s->total);
  for (int after = 0; after < 2; ++after)
    printf("%-6s top-1 %5.1f%% (%d)  top-5 %5.1f%% (%d)\n", after ? "after" : "before",
           PC(s->top1[after], s->total), s->top1[after], PC(s->top5[after], s->total), s->top5[after]);
  printf("inserts on %.1f%%, the right answer on %.1f%% (%d), at 1:%d 2:%d 3:%d 4:%d 5:%d later:%d\n",
         PC(s->inserts, s->total), PC(s->right, s->total), s->right,
         s->pos[0], s->pos[1], s->pos[2], s->pos[3], s->pos[4], s->pos[5]);
}

static void mishits(double p) {
  Stat s = {0};
  int full = 0, apostrophe = 0;
  for (int l = 0; l < nlines; ++l) {
    int len = strlen(lines[l].input);
    for (int i = 0; i < len; ++i) {
      char side[2];
      for (int k = 0, ns = sides(lines[l].input[i], side); k < ns; ++k) {
        char typed[MAXL], nb[MAXL] = {0};
        strcpy(typed, lines[l].input);
        typed[i] = side[k];
        for (int j = 0; j < len; ++j) nb[j] = j == i ? lines[l].input[i] : flag(typed[j], p);
        if (strchr(typed, '\'')) ++apostrophe;
        else if (syllables_in(typed) >= 0) ++full;
        score(&s, typed, nb, lines[l].expected);
      }
    }
  }
  report("all mis-hits", &s);
  printf("never acts: typed string is full pinyin %.1f%%, has an apostrophe %.1f%%\n",
         PC(full, s.total), PC(apostrophe, s.total));
}

static void correct(double p) {
  Stat s = {0};
  for (int l = 0; l < nlines; ++l) {
    char nb[MAXL] = {0};
    for (int j = 0; lines[l].input[j]; ++j) nb[j] = flag(lines[l].input[j], p);
    score(&s, lines[l].input, nb, lines[l].expected);
  }
  report("correct input (check.tsv unmodified)", &s);
}

static void prefix_noise(double p) {
  int prefixes = 0, noisy = 0, visible = 0;
  for (int l = 0; l < nlines; ++l) {
    int len = strlen(lines[l].input);
    char nb[MAXL] = {0};
    for (int j = 0; j < len; ++j) nb[j] = flag(lines[l].input[j], p);
    for (int m = 2; m < len; ++m) {
      char t[MAXL] = {0}, items[2][TEXT];
      memcpy(t, lines[l].input, m);
      ++prefixes;
      int at = 0;
      if (corrections(t, nb, items, &at, NULL)) ++noisy, visible += at < 5;
    }
  }
  printf("\n## unfinished correct prefixes: %d\ninserts on %.1f%% (%d), visible (position<=5) %.1f%% (%d)\n",
         prefixes, PC(noisy, prefixes), noisy, PC(visible, prefixes), visible);
}

static void latency(double p) {
  static double ms[20000];
  int n = 0, keys = 0, conversions = 0;
  for (int l = 0; l < nlines; ++l) {
    int len = strlen(lines[l].input), i = rnd() % len;
    char typed[MAXL], nb[MAXL] = {0}, side[2];
    strcpy(typed, lines[l].input);
    int ns = sides(typed[i], side);
    if (ns) nb[i] = typed[i], typed[i] = side[rnd() % ns];
    for (int j = 0; j < len; ++j) if (!ns || j != i) nb[j] = flag(typed[j], p);
    for (int m = 1; m <= len && n < 20000; ++m) {
      char t[MAXL] = {0}, items[2][TEXT];
      memcpy(t, typed, m);
      ++keys;
      retype(t);
      int at = 0, before = conversions;
      double start = now_ms();
      corrections(t, nb, items, &at, &conversions);
      double took = now_ms() - start;
      if (conversions != before) ms[n++] = took;
    }
  }
  if (!n) return;
  qsort(ms, n, sizeof *ms, by_double);
  printf("added latency, p=%.2f: converts on %d of %d keys (%.1f%%), %.2f swaps each; on those p50 %.2f ms, p95 %.2f ms, max %.2f ms\n",
         p, n, keys, PC(n, keys), (double)conversions / n, ms[n / 2], ms[n * 95 / 100], ms[n - 1]);
}

static int cmd_touch(const char* path, const char* swift, const char* part, double p) {
  load_syllables(swift);
  load_lines(path);
  seed = 0x54313152323121ULL;
  use("clothtype_pinyin");
  rime->set_option(session, "emoji", 0);
  printf("\n======== %s, flag probability for correctly hit letters %.2f ========\n", part, p);
  if (!strcmp(part, "latency")) latency(p);
  else if (!strcmp(part, "mishits")) mishits(p);
  else if (!strcmp(part, "correct")) correct(p);
  else if (!strcmp(part, "prefixes")) prefix_noise(p);
  else return 2;
  return 0;
}

int main(int argc, char** argv) {
  if (argc >= 6 && !strcmp(argv[1], "check")) {
    start(argv[2], argv[3]);
    int rc = cmd_check(argv[4], argv[5]);
    rime->finalize();
    return rc;
  } else if (argc >= 5 && !strcmp(argv[1], "cases")) {
    start(argv[2], argv[3]);
    int rc = cmd_cases(argv[4]);
    rime->finalize();
    return rc;
  } else if (argc == 4 && !strcmp(argv[1], "features")) {
    start(argv[2], argv[3]);
    int rc = cmd_features();
    rime->finalize();
    return rc;
  } else if (argc == 8 && !strcmp(argv[1], "touch")) {
    start(argv[2], argv[3]);
    int rc = cmd_touch(argv[4], argv[5], argv[6], atof(argv[7]));
    rime->finalize();
    return rc;
  } else if (argc >= 6 && !strcmp(argv[1], "dump")) {
    start(argv[2], argv[3]);
    int rc = cmd_dump(argv[4], argv[5], argc > 6 ? atoi(argv[6]) : 10);
    rime->finalize();
    return rc;
  }
  fprintf(stderr, "usage: pinyin-tool check|cases|features|touch|dump ...\n");
  return 2;
}
