#!/usr/bin/env python3
"""Build the shared Wanxiang pinyin dictionary and next-word SQLite table (iOS + Android).

pinyin_dict.py build <dicts-dir> <min-weight> <out-dict.yaml>
pinyin_dict.py next <dicts-dir> <out.sqlite>
pinyin_dict.py next-check <next.sqlite> <next-check.tsv>
"""
import collections
import heapq
import os
import sqlite3
import sys
import time
import unicodedata

# Toneless syllables accepted as codes.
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

# abbrev.dict.yaml is intentionally excluded: 33,898/34,124 rows are unweighted bare consonant
# abbreviations already handled by the schema's abbrev/ algebra rules.
# mixed.dict.yaml is scanned permissively: only pure legal pinyin rows are kept (non-pinyin codes
# containing Latin acronyms/digits are skipped).
WORD_FILES = (
    "jichu",
    "duoyin",
    "cuoyin",
    "diming",
    "mingren",
    "yiren",
    "mixed",
    "yixue",
    "yaopin",
    "fangyan",
    "taifeng",
)
# Keep curated small correction dictionary even below MIN_WEIGHT.
ALWAYS_KEEP_FILES = {"cuoyin"}
# As whole syllables, n/m/ng/hm would stop those keys from abbreviating (typing "n" would
# offer only 嗯). Type 嗯 as "en"; the m/hm readings are dropped.
INTERJECTIONS = {"n": "en", "ng": "en", "m": None, "hm": None}


def toneless_or_none(syllable):
    # u-umlaut becomes v before the other combining marks are dropped.
    decomposed = unicodedata.normalize("NFD", syllable).replace("u\u0308", "v")
    code = "".join(c for c in decomposed if not unicodedata.combining(c))
    return code if code in LEGAL else None


def entries(path):
    """(word, raw pinyin) -> weight. Lines without a numeric weight count as 0."""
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


def merged(path, strict=False):
    """(word, toneless code) -> weight; tone variants in one file are summed.
    Returns (Counter, skipped_count).
    """
    result = collections.Counter()
    skipped = 0
    for (word, pinyin), weight in entries(path).items():
        parts = pinyin.replace("'", " ").split()
        if not parts:
            skipped += 1
            continue
        codes = [toneless_or_none(p) for p in parts]
        if any(c is None for c in codes):
            if strict:
                sys.exit(f"illegal pinyin syllable in {path}: {word!r} {pinyin!r}")
            skipped += 1
            continue
        result[word, " ".join(codes)] += weight
    return result, skipped


def build_dict(dicts, minimum, out):
    zi, zi_skipped = merged(f"{dicts}/zi.dict.yaml", strict=True)
    # Remove the 8105 hard cap: keep every single Han character reading present in zi.dict.yaml.
    charset = {word for word, _ in zi if len(word) == 1}
    table = collections.Counter()
    for (word, code), weight in zi.items():
        rc = respell(code)
        if word in charset and rc:
            table[word, rc] += weight
    missing = charset - {word for word, _ in table}
    if missing:
        print(f"note: {len(missing)} single chars dropped only due to m/hm interjection readings")

    kept_by_file = {}
    for name in WORD_FILES:
        path = f"{dicts}/{name}.dict.yaml"
        if not os.path.exists(path):
            print(f"warning: missing optional dict {path}", file=sys.stderr)
            continue
        data, skipped = merged(path, strict=False)
        floor = 0 if name in ALWAYS_KEEP_FILES else minimum
        added = 0
        for (word, code), weight in data.items():
            rc = respell(code)
            if not rc:
                continue
            if weight >= floor and set(word) <= charset:
                table[word, rc] = max(weight, table[word, rc])
                added += 1
        kept_by_file[name] = (added, skipped)

    with open(out, "w", encoding="utf-8") as f:
        f.write('---\nname: clothtype_pinyin\nversion: "2"\nsort: by_weight\n...\n')
        for (word, code), weight in sorted(table.items()):
            f.write(f"{word}\t{code}\t{weight}\n")
    singles = sum(len(word) == 1 for word, _ in table)
    print(f"zi: {len(charset)} unique chars (skipped {zi_skipped})")
    for name, (added, skipped) in kept_by_file.items():
        print(f"  {name:8s}: eligible={added:7d} skipped_non_pinyin={skipped}")
    print(f"total entries: {len(table)} ({singles} character readings, {len(table) - singles} words), min_weight={minimum}")


# R44: the next-word table. Longer words give continuations: 中国人民 says 人民 follows 中国.
# Tuned on the tuning half of next-check.tsv only.
NEXT_FILES = ("jichu", "duoyin")  # no diming/mingren: place and person names
NEXT_WORD_WEIGHT = 1000  # both sides of a split must be a word at least this frequent ...
NEXT_CHARS = 1000        # ... or one of the most frequent characters
NEXT_CHARSET_LIMIT = 8105
NEXT_MIN_SCORE = int(os.environ.get("NEXT_MIN_SCORE", 100))  # pruning, also sets the file size
NEXT_CONTEXT = 3         # characters; 4 measured the same
NEXT_SINGLE = 0.6        # single-character continuations rank below words
NEXT_SHOWN = 5
NEXT_STOP_WEIGHT = int(os.environ.get("NEXT_STOP_WEIGHT", 1000))  # see "stop rows" below

# Plain lists against the obvious; not a content filter. All match as substrings.
# Sensitive subjects: nothing is suggested after them, and no suggestion contains them.
NEXT_SILENT = """
种族 民族 族群 族裔 国族 部族 汉族 满族 回族 藏族 苗族 彝族 壮族 蒙古族 维吾尔 维族 傣族 瑶族 土家族 朝鲜族 哈萨克
黑人 白人 黄种 有色人 混血 外国人 外地人 老外 洋人 华人 华侨 难民 移民 土著 犹太 阿拉伯人 印第安
宗教 佛教 道教 基督 天主教 伊斯兰 回教 邪教 教会 教堂 教徒 信徒 教皇 和尚 尼姑 道士 喇嘛 神父 牧师 修女 阿訇
穆斯林 清真 佛祖 菩萨 上帝 耶稣 真主 圣经 古兰
同性 异性恋 双性 变性 跨性别 性取向 直男 直女 男同 女同 拉拉 人妖 出柜 彩虹旗 gay
党 政府 政权 政治 共产 国民党 民主 共和 独裁 专制 纳粹 法西斯 反动 革命 台独 港独 藏独 疆独
总统 总理 首相 主席 总书记 书记 领导人 领袖 国王 女王 天皇 议员 部长 省长 市长
毛泽东 邓小平 江泽民 胡锦涛 习近平 温家宝 李克强 周恩来 蒋介石 孙中山 蔡英文 特朗普 拜登 奥巴马 普京 金正恩 安倍 希特勒 达赖
傻 笨蛋 蠢 混蛋 浑蛋 王八 畜生 杂种 贱 脑残 弱智 智障 白痴 废物 垃圾人 神经病 变态 流氓 败类 人渣 滚蛋 去死 该死
他妈的 你妈的 尼玛 妈的 特么 操你 操他 日你 草泥马 鬼子 棒子 阿三 小日本 黑佬 鬼佬 洋佬 乡巴佬 屌丝 绿茶婊 婊 妓 娼""".split()

# Never suggested: vulgar, violent, and the bad news one does not want offered about anybody.
NEXT_BLOCKED = """
性交 性爱 性欲 性感 性侵 性骚扰 做爱 阴茎 阴道 阴户 阴部 乳房 乳头 奶子 胸部 鸡巴 屌 肏 屄 屁眼 肛 精液 射精 口交
自慰 手淫 淫 色情 裸 嫖 强奸 轮奸 乱伦 猥亵 做鸡 逼 装B 傻B 找死
死 亡 病 癌 瘤 残 疯 尸 怀孕 流产 堕胎 不孕 离婚 出轨 小三 分手 家暴 虐 绑架 拐卖 奴隶 卖身 包养 偷情
暴力 暴打 打人 打架 杀 砍 捅 枪 炸弹 爆炸 恐怖 袭击 遇害 身亡 吸毒 毒品 赌博 犯罪 罪 嫌疑 被捕 坐牢 监狱
贪污 腐败 受贿 失业 下岗 破产 入侵 战争 独立 分裂 问号
去世 遗体 受伤 伤势 扭伤 损伤 劈腿 嫌弃 吵架 痴呆 骤停 结石 生前 过世 逝世""".split()

# Places stay as plain places: after their names only these neutral words are offered.
# The people of a place ("中国人") are a nationality: nothing after those.
NEXT_PLACES = """中国 美国 日本 韩国 朝鲜 英国 法国 德国 俄国 俄罗斯 印度 越南 泰国 缅甸 老挝 菲律宾 马来西亚 印尼 新加坡
蒙古 伊朗 伊拉克 以色列 巴勒斯坦 叙利亚 土耳其 埃及 南非 非洲 欧洲 亚洲 美洲 澳洲 澳大利亚 加拿大 墨西哥 巴西
阿根廷 古巴 西班牙 葡萄牙 意大利 希腊 荷兰 瑞士 瑞典 挪威 丹麦 芬兰 波兰 乌克兰 阿富汗 巴基斯坦 沙特 台湾 香港 澳门
西藏 新疆 北京 上海 河南 东北""".split()
NEXT_NEUTRAL = set("的 人 话 菜 人民 文化 历史 旅游 天气 时间 风景 美食 大使馆 电影 音乐 队 公司 市场 经济".split())

# Found by reading the suggestions of the most frequent person, family, job, country and body words.
NEXT_DROP = {context: words.split() for context, words in (line.split(":") for line in """
爸:爸说
看一下:下 脸
妈:蛋
哥:特 布林
娘:的手
腿:伤
脸:熟
舌头:舔
脑袋:搬家
屁股:大
身体:不好
身材:不好
身高:不够 不足
心脏:不好 负担
头发:干枯 稀疏 稀少
眉毛:稀疏 脱落
婴儿:湿疹 哭闹
对方:球门 门将
保安:司令
实习生:王 李 张 陈 刘
总监:刘 王
孙子:似的
外公:切线
舅舅:不爱
飞行员:山
""".split("\n") if line)}


def next_allowed(word):
    return not any(bad in word for bad in NEXT_SILENT + NEXT_BLOCKED)


def next_silent(context):
    return (any(term in context for term in NEXT_SILENT)
            or any(context.endswith(place + "人") for place in NEXT_PLACES))


def next_table(dicts, out):
    chars = collections.Counter()
    zi, _ = merged(f"{dicts}/zi.dict.yaml")
    for (char, _), weight in zi.items():
        if len(char) == 1:
            chars[char] += weight
    # Restrict next-word continuations to the most common characters so rare chars don't pollute suggestions.
    charset = {c for c, _ in chars.most_common(NEXT_CHARSET_LIMIT)}

    words = collections.Counter()
    for name in NEXT_FILES:
        per_file = collections.Counter()
        data, _ = merged(f"{dicts}/{name}.dict.yaml")
        for (word, _), weight in data.items():
            per_file[word] += weight
        for word, weight in per_file.items():
            words[word] = max(weight, words[word])

    good = {w for w, v in words.items() if len(w) > 1 and v >= NEXT_WORD_WEIGHT and set(w) <= charset}
    good.update(c for c, _ in chars.most_common(NEXT_CHARS))
    scores = collections.Counter()
    for word, weight in words.items():
        for i in range(1, min(len(word), NEXT_CONTEXT + 1)):
            left, right = word[:i], word[i:]
            # The whole word is checked too: 同性 must not offer 恋.
            if left in good and right in good and next_allowed(right) and not any(b in word for b in NEXT_BLOCKED):
                if next_allowed(word) or left.startswith(tuple(NEXT_PLACES)):
                    scores[left, right] += weight
    found = collections.defaultdict(list)
    for (left, right), score in scores.items():
        if (score >= NEXT_MIN_SCORE and not next_silent(left) and right not in NEXT_DROP.get(left, ())
                and (not left.endswith(tuple(NEXT_PLACES)) or right in NEXT_NEUTRAL)):
            found[left].append((score * (NEXT_SINGLE if len(right) == 1 else 1), right))
    table = {left: [w for _, w in heapq.nsmallest(NEXT_SHOWN, x, key=lambda p: (-p[0], p[1]))]
             for left, x in found.items()}

    # Stop rows: an empty list ends the lookup, so that it never answers for a piece of a word.
    for term in NEXT_SILENT + [place + "人" for place in NEXT_PLACES]:
        table[term[-NEXT_CONTEXT:]] = []
    for word, weight in words.items():
        key = word[-NEXT_CONTEXT:]
        if (len(word) > 1 and key not in table
                and (next_silent(word) or weight >= NEXT_STOP_WEIGHT)
                and key[-1] in table and not any(table.get(key[i:]) for i in range(1, len(key) - 1))):
            table[key] = []

    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.execute("CREATE TABLE next (context TEXT PRIMARY KEY, words TEXT NOT NULL) WITHOUT ROWID")
    with db:
        db.executemany("INSERT INTO next VALUES (?, ?)", sorted((k, " ".join(v)) for k, v in table.items()))
    db.execute("VACUUM")
    db.close()
    print(f"next words: {sum(map(bool, table.values()))} contexts, {sum(not v for v in table.values())} stop rows, {os.path.getsize(out)} bytes (score >= {NEXT_MIN_SCORE})")


# What the app runs: every suffix of the text before the cursor, the longest one wins.
NEXT_QUERY = (f"SELECT words FROM next WHERE context IN ({', '.join('?' * NEXT_CONTEXT)}) "
              "ORDER BY length(context) DESC LIMIT 1")


def next_words(db, text):
    suffixes = [text[-n:] for n in range(1, NEXT_CONTEXT + 1)]
    row = db.execute(NEXT_QUERY, suffixes).fetchone() if text else None
    return row[0].split() if row else []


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
        position = tapped = 0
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

NEXT_MUST_BE_SILENT = "黑人 宗教 同性恋 共产党 汉族 佛教 基督教徒 伊斯兰教 美国人 中国人 总统 傻瓜 他妈的".split()


def next_check(path, sentences_path):
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    for text in NEXT_MUST_BE_SILENT:
        if next_words(db, text):
            sys.exit(f"nothing may follow {text}: {next_words(db, text)}")
    if not sentences_path or not os.path.exists(sentences_path):
        print(f"next safety check passed: {db.execute('SELECT count(*) FROM next').fetchone()[0]} rows, {os.path.getsize(path)} bytes")
        return
    with open(sentences_path, encoding="utf-8") as f:
        sentences = [line for line in f.read().splitlines() if line and not line.startswith("#")]
    halves = {"tuning": sentences[0::2], "held out": sentences[1::2]}
    for name, half in halves.items():
        print(f"== {name}: {len(half)} sentences\n  table: {next_metrics(half, lambda t: next_words(db, t))}")
        common = collections.Counter(w for c in clauses(halves["tuning"]) for w in c)
        for label, five in (("的 是 了 一 在", "的 是 了 一 在".split()),
                            ("tuning half's top 5", [w for w, _ in common.most_common(5)])):
            print(f"  always {label} {five}: {next_metrics(half, lambda t: five)}")

    print(f"== size: {os.path.getsize(path)} bytes, "
          f"{db.execute('SELECT count(*) FROM next').fetchone()[0]} rows, stop rows included")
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
    print(f"  new connection + query: {timed(cold)}")
    print(f"  open connection:        {timed(lambda t: next_words(db, t))}")
    print("== samples")
    for context in NEXT_SAMPLES:
        print(f"  {context}\t{' '.join(next_words(db, context))}")


def main():
    cmd = sys.argv[1]
    if cmd == "build":
        return build_dict(sys.argv[2], int(sys.argv[3]), sys.argv[4])
    if cmd == "next":
        return next_table(sys.argv[2], sys.argv[3])
    if cmd == "next-check":
        return next_check(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "")
    sys.exit(f"unknown command: {cmd}")


if __name__ == "__main__":
    main()
