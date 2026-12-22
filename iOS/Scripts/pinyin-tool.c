// Host-only build helper for build-pinyin-data.sh, using the librime C API.
//   pinyin-tool charset <data> <user>              syllables on stdin -> characters tagged 'a'
//   pinyin-tool check <data> <user> <check.tsv> <schema>   hit rates and keystroke latency
//   pinyin-tool cases <data> <user> <variants.tsv>         every line must hold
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
  traits.distribution_name = "ClothType";
  traits.distribution_code_name = "ClothType";
  traits.distribution_version = "1";
  traits.app_name = "rime.clothtype";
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
  } else {
    fprintf(stderr, "usage: pinyin-tool charset|check|cases <data> <user> [file] [schema]\n");
    return 2;
  }
  rime->finalize();
  return 0;
}
