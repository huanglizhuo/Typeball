// Host-only build helper for build-pinyin-data.sh, using the librime C API.
//   pinyin-tool charset <data> <user>              syllables on stdin -> characters tagged 'a'
//   pinyin-tool check <data> <user> <check.tsv> <schema>   hit rates and keystroke latency
//   pinyin-tool cases <data> <user> <variants.tsv>         every line must hold
//   pinyin-tool touch <data> <user> <check.tsv> <EnglishMix.swift> <part> <p>   R21 on mis-hits
// Never calls start_maintenance: the data must already be deployed in <data>/build,
// which is exactly how the keyboard extension starts librime.
#include <rime_api.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// Stated pass thresholds (percent of check.tsv lines).
#define MIN_TOP1 75
#define MIN_TOP5 90

static RimeApi* rime;
static RimeSessionId session;

// select_schema succeeds even for a schema that does not exist, so read it back.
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

static void start(const char* data, const char* user) {
  static char prebuilt[4096], staging[4096];
  static const char* modules[] = {"default", NULL};
  snprintf(prebuilt, sizeof prebuilt, "%s/build", data);
  snprintf(staging, sizeof staging, "%s/build", user);
  RIME_STRUCT(RimeTraits, traits);
  traits.shared_data_dir = data;
  traits.prebuilt_data_dir = prebuilt;
  traits.user_data_dir = user;
  traits.staging_dir = staging;
  traits.modules = modules;
  traits.distribution_name = "Typeball";
  traits.distribution_code_name = "Typeball";
  traits.distribution_version = "1";
  traits.app_name = "rime.typeball";
  traits.min_log_level = 2;  // errors only
  traits.log_dir = "";       // no log files
  rime = rime_get_api();
  rime->setup(&traits);
  rime->initialize(&traits);
  session = rime->create_session();
  if (!session) {
    fprintf(stderr, "cannot start a session from %s\n", data);
    exit(1);
  }
}

static void charset(void) {
  char syllable[16];
  while (scanf("%15s", syllable) == 1) {
    rime->set_input(session, syllable);
    RimeCandidateListIterator it = {0};
    if (!rime->candidate_list_begin(session, &it)) continue;
    while (rime->candidate_list_next(&it)) {
      const char* tags = it.candidate.comment;
      // one Han character (3 or 4 UTF-8 bytes) in 通用规范汉字表, tag 'a'
      size_t n = strlen(it.candidate.text);
      if ((n == 3 || n == 4) && tags && strchr(tags, 'a')) puts(it.candidate.text);
    }
    rime->candidate_list_end(&it);
  }
}

// Position (0-based) of expected among the first five candidates, else -1.
static int rank(const char* input, const char* expected, char* first, size_t size) {
  int found = -1, i = 0;
  rime->clear_composition(session);
  for (const char* c = input; *c; ++c) rime->process_key(session, *c, 0);
  first[0] = 0;
  RimeCandidateListIterator it = {0};
  if (!rime->candidate_list_begin(session, &it)) return found;
  for (; i < 5 && found < 0 && rime->candidate_list_next(&it); ++i) {
    if (i == 0) snprintf(first, size, "%s", it.candidate.text);
    if (!strcmp(it.candidate.text, expected)) found = i;
  }
  rime->candidate_list_end(&it);
  return found;
}

static int by_value(const void* a, const void* b) {
  double d = *(const double*)a - *(const double*)b;
  return d < 0 ? -1 : d > 0;
}

static double now_ms(void) {
  return clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e6;
}

static const char* LONG_INPUTS[] = {
    "jintiantianqizhenhaowomenyiqiqugongyuansanbuba",
    "rengongzhinengzhengzaigaibianwomendeshenghuofangshi",
    "qingbazhefenwenjianfageiwomingtianxiawukaihuiyaoyong",
    "zhonghuarenmingongheguoshiyigeweidadeguojia",
    "wozuotianwanshangzaijiakandianyingkandaoshierdiancaishuijiao",
    "nhwmzgbjsmrgznzshshhxxnhwmzgbj",
    "xianzaideshoujizhifufeichangfangbianchumenbuyongdaiqianbao",
};

// schema<TAB>input<TAB>expected<TAB>worst accepted position (1 = first choice)
static int cases(const char* path) {
  FILE* f = fopen(path, "r");
  if (!f) { perror(path); return 1; }
  char line[512], first[256], schema[64], input[128], expected[128];
  int total = 0, failed = 0, worst;
  while (fgets(line, sizeof line, f)) {
    if (line[0] == '#' || sscanf(line, "%63s %127s %127s %d", schema, input, expected, &worst) != 4)
      continue;
    use(schema);
    int r = rank(input, expected, first, sizeof first);
    ++total;
    if (r < 0 || r >= worst) {
      ++failed;
      printf("FAIL %s %s: expected %s within %d, got first %s, position %d\n", schema, input,
             expected, worst, first, r + 1);
    }
  }
  fclose(f);
  printf("cases: %d/%d passed\n", total - failed, total);
  return failed || !total;
}

static int check(const char* path) {
  FILE* f = fopen(path, "r");
  if (!f) { perror(path); return 1; }
  char line[512], first[256];
  int total = 0, top1 = 0, top5 = 0;
  while (fgets(line, sizeof line, f)) {
    line[strcspn(line, "\r\n")] = 0;
    char* expected = strchr(line, '\t');
    if (line[0] == '#' || !expected) continue;
    *expected++ = 0;
    int r = rank(line, expected, first, sizeof first);
    ++total;
    top1 += r == 0;
    top5 += r >= 0;
    if (r != 0)
      printf("miss %s: expected %s, got %s (%s)\n", line, expected, first,
             r < 0 ? "not in top 5" : "in top 5");
  }
  fclose(f);
  if (!total) { fprintf(stderr, "no check lines in %s\n", path); return 1; }

  // What the app does per key: process it, then read the context (preedit + first page).
  static double ms[4096];
  int n = 0;
  for (int pass = 0; pass < 5; ++pass)
    for (size_t i = 0; i < sizeof LONG_INPUTS / sizeof *LONG_INPUTS; ++i) {
      rime->clear_composition(session);
      for (const char* c = LONG_INPUTS[i]; *c && n < 4096; ++c) {
        double t = now_ms();
        rime->process_key(session, *c, 0);
        RIME_STRUCT(RimeContext, context);
        if (rime->get_context(session, &context)) {
          if (pass == 0 && !c[1])
            printf("preedit: %s\n  -> %s\n", context.composition.preedit,
                   context.menu.num_candidates ? context.menu.candidates[0].text : "");
          rime->free_context(&context);
        }
        ms[n++] = now_ms() - t;
      }
    }
  qsort(ms, n, sizeof *ms, by_value);

  double p1 = 100.0 * top1 / total, p5 = 100.0 * top5 / total;
  printf("top-1 %d/%d = %.1f%% (min %d%%), top-5 %d/%d = %.1f%% (min %d%%)\n",
         top1, total, p1, MIN_TOP1, top5, total, p5, MIN_TOP5);
  printf("keystroke latency over %d keys: p50 %.2f ms, p95 %.2f ms, max %.2f ms\n",
         n, ms[n / 2], ms[n * 95 / 100], ms[n - 1]);
  return p1 < MIN_TOP1 || p5 < MIN_TOP5;
}

// ---- touch: R21 neighbour-key correction on synthetic mis-hits; mirrors PinyinEngine.corrections ----
#define MAXL 128     // letters in one input
#define TEXT 192     // bytes per candidate
#define SCANNED 10   // candidates tested for "converts the whole input"
#define SHOWN 16     // originals kept, enough to rank within the first 5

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

// Fewest syllables that spell s, or -1.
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
  rime->clear_composition(session);  // set_input alone keeps earlier selections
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

// Would Return commit exactly candidate i, leaving no typed letters over?
static int converts_all(int i, const char* text) {
  int all = 0;
  rime->highlight_candidate(session, i);  // false when i is already highlighted
  RIME_STRUCT(RimeContext, context);
  if (rime->get_context(session, &context)) {
    all = context.commit_text_preview && !strcmp(context.commit_text_preview, text);
    rime->free_context(&context);
  }
  return all;
}

// Leading whole candidates of the current composition not in skip, at most limit; -1 if the first is not whole.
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

// Up to two corrections of typed (nb: flagged neighbour per letter, 0 = none) and where they go.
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
    // fewest syllables first, then the later letter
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

// Position (1-based, 0 = not listed) of expected once the items are inserted before index at.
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
// A correctly hit letter is flagged toward a random neighbour with probability p.
static char flag(char c, double p) {
  char s[2];
  int n = sides(c, s);
  unsigned a = rnd(), b = rnd();
  return n && a % 1000 < p * 1000 ? s[b % n] : 0;
}

#define PC(a, b) (100.0 * (a) / ((b) ? (b) : 1))

typedef struct { int total, top1[2], top5[2], inserts, right, pos[6]; } Stat;

// Ranks of the expected word before and after.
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

// every mis-hit of every line: each letter replaced by each same-row neighbour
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

// correct input, every letter as typed
static void correct(double p) {
  Stat s = {0};
  for (int l = 0; l < nlines; ++l) {
    char nb[MAXL] = {0};
    for (int j = 0; lines[l].input[j]; ++j) nb[j] = flag(lines[l].input[j], p);
    score(&s, lines[l].input, nb, lines[l].expected);
  }
  report("correct input (check.tsv unmodified)", &s);
}

// noise while typing correct input: every unfinished prefix of 2+ letters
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

// What corrections adds per keystroke, over every prefix of one mis-hit per line.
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
      retype(t);  // the keystroke itself, not timed
      int at = 0, before = conversions;
      double start = now_ms();
      corrections(t, nb, items, &at, &conversions);
      double took = now_ms() - start;
      if (conversions != before) ms[n++] = took;
    }
  }
  if (!n) return;
  qsort(ms, n, sizeof *ms, by_value);
  printf("added latency, p=%.2f: converts on %d of %d keys (%.1f%%), %.2f swaps each; on those p50 %.2f ms, p95 %.2f ms, max %.2f ms\n",
         p, n, keys, PC(n, keys), (double)conversions / n, ms[n / 2], ms[n * 95 / 100], ms[n - 1]);
}

// part: mishits | correct | prefixes | latency
static int touch(const char* path, const char* swift, const char* part, double p) {
  load_syllables(swift);
  load_lines(path);
  seed = 0x54313152323121ULL;
  use("clothtype_pinyin");
  printf("\n======== %s, flag probability for correctly hit letters %.2f ========\n", part, p);
  if (!strcmp(part, "latency")) latency(p);
  else if (!strcmp(part, "mishits")) mishits(p);
  else if (!strcmp(part, "correct")) correct(p);
  else if (!strcmp(part, "prefixes")) prefix_noise(p);
  else return 2;
  return 0;
}

int main(int argc, char** argv) {
  if (argc >= 4 && !strcmp(argv[1], "charset")) {
    start(argv[2], argv[3]);
    use("clothtype_pinyin");
    charset();
  } else if (argc == 6 && !strcmp(argv[1], "check")) {
    start(argv[2], argv[3]);
    use(argv[5]);
    return check(argv[4]);
  } else if (argc == 5 && !strcmp(argv[1], "cases")) {
    start(argv[2], argv[3]);
    return cases(argv[4]);
  } else if (argc == 8 && !strcmp(argv[1], "touch")) {
    start(argv[2], argv[3]);
    return touch(argv[4], argv[5], argv[6], atof(argv[7]));
  } else {
    fprintf(stderr, "usage: pinyin-tool charset|check|cases|touch <data> <user> [file] [schema]\n");
    return 2;
  }
  rime->finalize();
  return 0;
}
