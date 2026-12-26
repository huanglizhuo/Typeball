#!/usr/bin/env python3
"""Trim the Wanxiang dictionaries into one toneless Rime dictionary.

pinyin_dict.py syllables <dicts-dir>                       # every toneless syllable in zi
pinyin_dict.py build <dicts-dir> <charset.txt> <min> <out>  # write the trimmed dict.yaml
pinyin_dict.py next <dicts-dir> <charset.txt> <out.sqlite>  # R44: next-word table
pinyin_dict.py next-check <next.sqlite> <next-check.tsv>    # R44.4: measure it
"""
import collections
import heapq
import os
import sqlite3
import sys
import time
import unicodedata

# Toneless syllables accepted as codes. Anything else aborts the build.
LEGAL = set("""
a ai an ang ao ba bai ban bang bao bei ben beng bi bian biang biao bie bin bing bo bu
ca cai can cang cao ce cei cen ceng cha chai chan chang chao che chen cheng chi chong chou
chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo
da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo
e ei en eng er fa fan fang fei fen feng fiao fo fou fu
ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo
ha hai han hang hao he hei hen heng hm hong hou hu hua huai huan huang hui hun huo
ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun
ka kai kan kang kao ke kei ken keng kong kou ku kua kuai kuan kuang kui kun kuo
la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan
lun luo lv lve
m ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu
n na nai nan nang nao ne nei nen neng ng ni nian niang niao nie nin ning niu nong nou nu
nuan nun nuo nv nve
o ou pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu
qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun
ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo
sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu
shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo
ta tai tan tang tao te tei teng ti tian tiao tie ting tong tou tu tuan tui tun tuo
wa wai wan wang wei wen weng wo wu
xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun
ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun
za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi zhong
zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
""".split())

WORD_FILES = ("jichu", "duoyin", "diming", "mingren")
# As whole syllables, n/m/ng/hm would stop those keys from abbreviating (typing "n" would
# offer only 嗯). Type 嗯 as "en"; the m/hm readings are dropped.
INTERJECTIONS = {"n": "en", "ng": "en", "m": None, "hm": None}


def toneless(syllable):
    # u-umlaut becomes v before the other combining marks are dropped.
    decomposed = unicodedata.normalize("NFD", syllable).replace("u\u0308", "v")
    code = "".join(c for c in decomposed if not unicodedata.combining(c))
    if code not in LEGAL:
        sys.exit(f"illegal pinyin syllable: {syllable!r} -> {code!r}")
    return code


def entries(path):
    """(word, toned pinyin) -> weight. Lines without a numeric weight count as 0."""
    result = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.rstrip() == "...":
                break
        for line in f:
            fields = line.rstrip("\n").split("\t")
            if line.startswith("#") or len(fields) < 2:
                continue
            weight = int(fields[2]) if len(fields) > 2 and fields[2].isdigit() else 0
            key = (fields[0], fields[1])
            result[key] = max(weight, result.get(key, 0))
    return result


def respell(code):
    """Apply INTERJECTIONS to a space-separated code; None if the entry has to go."""
    syllables = [INTERJECTIONS.get(s, s) for s in code.split()]
    return None if None in syllables else " ".join(syllables)


def merged(path):
    """(word, toneless code) -> weight; tone variants in one file are summed."""
    result = collections.Counter()
    for (word, pinyin), weight in entries(path).items():
        result[word, " ".join(map(toneless, pinyin.split()))] += weight
    return result


# R44: the next-word table. Longer words give continuations: 中国人民 says 人民 follows 中国.
# Tuned on the tuning half of next-check.tsv only.
NEXT_FILES = ("jichu", "duoyin")  # no diming/mingren: place and person names
NEXT_WORD_WEIGHT = 1000  # both sides of a split must be a word at least this frequent ...
NEXT_CHARS = 1000        # ... or one of the most frequent characters
NEXT_MIN_SCORE = int(os.environ.get("NEXT_MIN_SCORE", 100))  # pruning, also sets the file size
NEXT_CONTEXT = 3         # characters; 4 measured the same
NEXT_SINGLE = 0.6        # single-character continuations rank below words
NEXT_SHOWN = 5
# Never suggested, nor suggested after. A short list against the obvious, not a content filter.
# ponytail: substring blocklist; review the table by eye when the dictionary pin moves.
NEXT_BLOCKED = """性交 性爱 性欲 性感 做爱 阴茎 阴道 阴户 阴部 乳房 乳头 奶子 鸡巴 屌 肏 屄 屁眼 肛 精液 射精 口交
自慰 手淫 淫 色情 裸 嫖 娼 妓 婊 强奸 轮奸 乱伦 猥亵 做鸡 傻逼 傻B 牛逼 装逼 逼样 尼玛 特么 他妈 你妈的 妈的 操你
操他 日你 去死 找死 该死 贱人 贱货 滚蛋 王八 杂种 畜生 脑残 弱智 智障 白痴 废物 垃圾人 杀人 杀死 自杀 尸 吸毒
毒品 赌博 出轨 小三 奴隶""".split()


def next_table(dicts, charset_path, out):
    with open(charset_path, encoding="utf-8") as f:
        charset = set(f.read().split())
    words = collections.Counter()
    for name in NEXT_FILES:
        per_file = collections.Counter()
        for (word, _), weight in merged(f"{dicts}/{name}.dict.yaml").items():
            per_file[word] += weight
        for word, weight in per_file.items():
            words[word] = max(weight, words[word])
    chars = collections.Counter()
    for (char, _), weight in merged(f"{dicts}/zi.dict.yaml").items():
        if char in charset:
            chars[char] += weight

    def clean(text):
        return not any(bad in text for bad in NEXT_BLOCKED)

    good = {w for w, v in words.items() if len(w) > 1 and v >= NEXT_WORD_WEIGHT and set(w) <= charset}
    good.update(c for c, _ in chars.most_common(NEXT_CHARS))
    good = {w for w in good if clean(w)}
    scores = collections.Counter()
    for word, weight in words.items():
        for i in range(1, min(len(word), NEXT_CONTEXT + 1)):
            left, right = word[:i], word[i:]
            if left in good and right in good and clean(word):
                scores[left, right] += weight
    found = collections.defaultdict(list)
    for (left, right), score in scores.items():
        if score >= NEXT_MIN_SCORE:
            found[left].append((score * (NEXT_SINGLE if len(right) == 1 else 1), right))
    table = {left: [w for _, w in heapq.nsmallest(NEXT_SHOWN, x, key=lambda p: (-p[0], p[1]))]
             for left, x in found.items()}
    # A short list is filled up from the context's own suffixes, so the phone does one lookup.
    for left in sorted(table, key=lambda k: (len(k), k)):
        for i in range(1, len(left)):
            for word in table.get(left[i:], []):
                if len(table[left]) < NEXT_SHOWN and word not in table[left]:
                    table[left].append(word)

    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.execute("CREATE TABLE next (context TEXT PRIMARY KEY, words TEXT NOT NULL) WITHOUT ROWID")
    with db:
        db.executemany("INSERT INTO next VALUES (?, ?)", sorted((k, " ".join(v)) for k, v in table.items()))
    db.execute("VACUUM")
    db.close()
    print(f"next words: {len(table)} contexts, {os.path.getsize(out)} bytes (score >= {NEXT_MIN_SCORE})")


# What the app would run: every suffix of the text before the cursor, the longest one wins.
NEXT_QUERY = (f"SELECT words FROM next WHERE context IN ({', '.join('?' * NEXT_CONTEXT)}) "
              "ORDER BY length(context) DESC LIMIT 1")


def next_words(db, text):
    suffixes = [text[-n:] for n in range(1, NEXT_CONTEXT + 1)]
    row = db.execute(NEXT_QUERY, suffixes).fetchone() if text else None
    return row[0].split(" ") if row else []


def clauses(sentences):
    """Word lists; punctuation ends the context."""
    for sentence in sentences:
        clause = []
        for token in sentence.split() + ["。"]:
            if token not in "，。？！":
                clause.append(token)
            elif clause:
                yield clause
                clause = []


def next_metrics(sentences, suggest):
    boundaries = shown = saved = characters = 0
    exact, prefix = collections.Counter(), collections.Counter()
    for clause in clauses(sentences):
        text = "".join(clause)
        characters += len(text)
        position = tapped = 0  # tapped: end of what earlier taps already typed
        for word, following in zip(clause, clause[1:]):
            position += len(word)
            suggested = suggest(text[:position])
            boundaries += 1
            shown += bool(suggested)
            for k in (1, 3, 5):
                exact[k] += following in suggested[:k]
                prefix[k] += any(text.startswith(w, position) for w in suggested[:k])
            if position >= tapped:
                length = max((len(w) for w in suggested if text.startswith(w, position)), default=0)
                saved += length
                tapped = position + length if length else tapped

    def percent(n, of=boundaries):
        return f"{100 * n / max(of, 1):5.1f}%"
    return (f"{boundaries} boundaries, shown {percent(shown)}\n"
            f"    next word        top1 {percent(exact[1])}  top3 {percent(exact[3])}  top5 {percent(exact[5])}"
            f"  (when shown, top5 {percent(exact[5], shown)})\n"
            f"    prefix of rest   top1 {percent(prefix[1])}  top3 {percent(prefix[3])}  top5 {percent(prefix[5])}"
            f"  (when shown, top5 {percent(prefix[5], shown)})\n"
            f"    characters saved per 100: {100 * saved / characters:.1f}")


NEXT_SAMPLES = """我 你 他 我们 你们 今天 明天 昨天 现在 晚上 早上 周末 一起 可以 没有 有没有 什么 怎么 这个 那个
一下 看一下 吃 喝 去 想 要 会 工作 公司 会议 项目 问题 时间 电话 消息 谢谢 不好意思 知道 觉得 喜欢 开会 回家
生日 身体 天气 老板 麻烦 请""".split()


def next_check(path, sentences_path):
    with open(sentences_path, encoding="utf-8") as f:
        sentences = [line for line in f.read().splitlines() if line and not line.startswith("#")]
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    halves = {"tuning": sentences[0::2], "held out": sentences[1::2]}
    for name, half in halves.items():
        print(f"== {name}: {len(half)} sentences\n  table: {next_metrics(half, lambda t: next_words(db, t))}")
        # Baselines: always the same five, by the dictionary's weights or counted on the tuning half.
        common = collections.Counter(w for c in clauses(halves["tuning"]) for w in c)
        for label, five in (("的 是 了 一 在", "的 是 了 一 在".split()),
                            ("tuning half's top 5", [w for w, _ in common.most_common(5)])):
            print(f"  always {label} {five}: {next_metrics(half, lambda t: five)}")

    print(f"== size: {os.path.getsize(path)} bytes, "
          f"{db.execute('SELECT count(*) FROM next').fetchone()[0]} contexts")
    texts = [("".join(c[:i])) for c in clauses(sentences) for i in range(1, len(c))]

    def timed(lookup):
        times = []
        for text in texts:
            start = time.perf_counter()
            lookup(text)
            times.append((time.perf_counter() - start) * 1000)
        times.sort()
        return f"median {times[len(times) // 2]:.3f} ms, p99 {times[len(times) * 99 // 100]:.3f} ms, max {times[-1]:.3f} ms"

    def cold(text):
        fresh = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
        next_words(fresh, text)
        fresh.close()
    # The OS file cache stays warm: this is "first query of a new connection", not a cold disk.
    print(f"  new connection + query: {timed(cold)}")
    print(f"  open connection:        {timed(lambda t: next_words(db, t))}")
    print("== samples")
    for context in NEXT_SAMPLES:
        print(f"  {context}\t{' '.join(next_words(db, context))}")


def main():
    command, dicts = sys.argv[1], sys.argv[2]
    if command == "next":
        return next_table(dicts, sys.argv[3], sys.argv[4])
    if command == "next-check":
        return next_check(dicts, sys.argv[3])
    zi = merged(f"{dicts}/zi.dict.yaml")
    if command == "syllables":
        print("\n".join(sorted({code for _, code in zi})))
        return

    charset_path, minimum, out = sys.argv[3], int(sys.argv[4]), sys.argv[5]
    with open(charset_path, encoding="utf-8") as f:
        charset = set(f.read().split())
    # Every reading of every kept character, whatever its weight.
    table = collections.Counter()
    for (word, code), weight in zi.items():
        if word in charset and respell(code):
            table[word, respell(code)] += weight
    missing = charset - {word for word, _ in table}
    if missing:
        sys.exit(f"characters left without a reading: {''.join(sorted(missing))}")
    for name in WORD_FILES:
        # Across files the same (word, code) is the same count seen twice: keep the max.
        for (word, code), weight in merged(f"{dicts}/{name}.dict.yaml").items():
            code = respell(code)
            if code and weight >= minimum and set(word) <= charset:
                table[word, code] = max(weight, table[word, code])

    with open(out, "w", encoding="utf-8") as f:
        f.write('---\nname: clothtype_pinyin\nversion: "1"\nsort: by_weight\n...\n')
        for (word, code), weight in sorted(table.items()):
            f.write(f"{word}\t{code}\t{weight}\n")
    singles = sum(len(word) == 1 for word, _ in table)
    print(f"entries: {len(table)} ({singles} character readings, {len(table) - singles} words); "
          f"charset {len(charset)}, all typeable")


main()
