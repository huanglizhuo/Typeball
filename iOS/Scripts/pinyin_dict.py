#!/usr/bin/env python3
"""Trim the Wanxiang dictionaries into one toneless Rime dictionary.

pinyin_dict.py syllables <dicts-dir>                       # every toneless syllable in zi
pinyin_dict.py build <dicts-dir> <charset.txt> <min> <out>  # write the trimmed dict.yaml
"""
import collections
import sys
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


def main():
    command, dicts = sys.argv[1], sys.argv[2]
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
