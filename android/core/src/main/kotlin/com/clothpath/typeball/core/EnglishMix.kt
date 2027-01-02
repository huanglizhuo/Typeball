package com.clothpath.typeball.core

/**
 * R31 打拼音时给出的英文词。词表 mixed-words.txt（[text]，一行一个词）的写法优先；
 * 其余来自英文模型的词汇，照打出的字母显示。
 */
class EnglishMix(text: String = "") {
    private val words = text.split("\n").map { it.trim() }.filter { it.isNotEmpty() }
    private val byLetters = HashMap<String, String>().also { map ->
        for (word in words) map.putIfAbsent(word.lowercase(), word)
    }

    /** 词表里这个词的写法。 */
    fun spelling(lowercased: String): String? = byLetters[lowercased]

    /** 等于所打字母的词，以及（4 个字母起）一个补全。 */
    fun offers(letters: String, model: EnglishLanguageModel?): Offers {
        if (letters.length < 2 || !letters.all { it in 'a'..'z' }) return Offers()
        val equal = byLetters[letters]
            ?: letters.takeIf { (model?.logFrequency(letters) ?: -99.0) >= MIN_LOG_FREQUENCY }
        if (letters.length < 4) return Offers(equal)
        val completion = words.firstOrNull { it.length > letters.length && it.lowercase().startsWith(letters) }
            ?: model?.completion(letters, MIN_LOG_FREQUENCY)
        return Offers(equal, completion)
    }

    data class Offers(val equal: String? = null, val completion: String? = null)

    /** [index] 是中文候选在原列表里的下标，英文为 null；邻键纠错另带 [correction]（R21）。 */
    data class Entry(val word: String, val index: Int?, val correction: PinyinEngine.Correction? = null)

    companion object {
        /** 只凭模型词汇给出的词，至少要有这么常见（log10 概率）。 */
        const val MIN_LOG_FREQUENCY = -5.0

        /** 普通拼音的全部音节（ü 写作 v）。 */
        val syllables: Set<String> = """
            a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu ca cai can cang cao ce cen ceng
            cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu
            cuan cui cun cuo da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo
            e ei en eng er fa fan fang fei fen feng fiao fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai
            guan guang gui gun guo ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia
            jian jiang jiao jie jin jing jiong jiu ju juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai
            kuan kuang kui kun kuo la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu
            luan lue lun luo lv lve ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan
            nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nue nun nuo nv nve o ou pa pai pan
            pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong qiu qu quan
            que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao se sen seng sha shai
            shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui
            sun suo ta tai tan tang tao te tei teng ti tian tiao tie ting tong tou tu tuan tui tun tuo wa wai wan wang wei
            wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan yang yao ye yi yin ying yo
            yong you yu yuan yue yun za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi
            zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
        """.split(Regex("\\s+")).filter { it.isNotEmpty() }.toSet()

        /** 这串字母能否整个分成完整的音节。 */
        fun isFullPinyin(letters: String) = syllableCount(letters) != null

        /** 这串字母整个分成音节时最少几个；分不成为 null。 */
        fun syllableCount(letters: String): Int? {
            val fewest = arrayOfNulls<Int>(letters.length + 1).also { it[0] = 0 }
            for (end in 1..letters.length) {
                fewest[end] = (maxOf(0, end - 6) until end).mapNotNull {
                    if (letters.substring(it, end) in syllables) fewest[it]?.plus(1) else null
                }.minOrNull()
            }
            return fewest[letters.length]
        }

        /** 把英文排进中文候选。[shuangpin] 为真时，≤3 字母可能是双拼完整音节，不抢占前两位。 */
        fun merge(letters: String, chinese: List<String>, offers: Offers, shuangpin: Boolean = false): List<Entry> {
            val result = chinese.mapIndexedTo(ArrayList()) { index, word -> Entry(word, index) }
            var after = 0
            offers.equal?.let {
                val first = when {
                    shuangpin && letters.length <= 3 -> 2
                    isFullPinyin(letters) -> 2
                    letters.length >= 4 -> 0
                    else -> 1
                }
                val place = minOf(result.size, first)
                result.add(place, Entry(it, null))
                after = place + 1
            }
            offers.completion?.let { result.add(minOf(result.size, maxOf(after, 2)), Entry(it, null)) }
            return result
        }
    }
}
