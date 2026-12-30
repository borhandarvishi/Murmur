import Foundation

/// A downloadable model file for one or more languages.
public struct LanguagePack: Identifiable, Hashable, Sendable {
    public let id: String
    /// The codes this pack is used for. A pack may also know a language another pack is better at.
    public let languages: [String]
    /// Of the compressed download, in bytes.
    public let size: Int
    public let sha256: String

    public var url: URL {
        URL(string: "\(LanguageCatalog.source)/models/\(id).tzf.gz")!
    }

    public var megabytes: Int { Int((Double(size) / 1_000_000).rounded()) }

    public var name: String {
        id == "ar" ? "Arabic, with \(languages.count - 1) dialects" : languages.map(LanguageCatalog.name).joined(separator: ", ")
    }
}

public enum LanguageCatalog {
    /// Telegram's model files at a fixed revision, so the checksums below keep matching.
    static let source = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

    public static func pack(for language: String) -> LanguagePack? {
        packs.first { $0.languages.contains(language) }
    }

    /// The catalog's code for a language, which may name its script or region: "zh" is "zh-Hans".
    public static func language(closestTo code: String) -> String? {
        let all = packs.flatMap(\.languages)
        return all.first { $0 == code } ?? all.first { $0.hasPrefix(code + "-") }
    }

    public static func name(_ code: String) -> String {
        names[code] ?? Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
    }

    /// What its speakers call it.
    public static func nativeName(_ code: String) -> String? {
        let base = String(code.prefix { $0.isLetter })
        return Locale(identifier: base).localizedString(forLanguageCode: base)
    }

    public static func isRightToLeft(_ code: String) -> Bool {
        ["fa", "ar", "ur", "he", "ku-Sorani"].contains(code) || code.hasPrefix("ar-")
    }

    private static let names = [
        "ar-EG": "Arabic (Egypt)", "ar-Levantine": "Arabic (Levant)", "ar-Gulf": "Arabic (Gulf)",
        "ar-IQ": "Arabic (Iraq)", "ar-MA": "Arabic (Morocco)", "ar-DZ": "Arabic (Algeria)", "ar-TN": "Arabic (Tunisia)",
        "ar-LY": "Arabic (Libya)", "ar-SD": "Arabic (Sudan)", "ar-YE": "Arabic (Yemen)", "ar-MR": "Arabic (Mauritania)",
        "ku-Kurmanji": "Kurdish (Kurmanji)", "ku-Sorani": "Kurdish (Sorani)",
        "zh-Hans": "Chinese (Simplified)", "zh-Hant": "Chinese (Traditional)",
        "ja-Hira": "Japanese (Hiragana)", "ja-Kana": "Japanese (Katakana)",
        "hi-Deva": "Hindi (Devanagari)", "mr-Deva": "Marathi (Devanagari)",
        "uz-Latn": "Uzbek (Latin)", "uz-Latin-Russian": "Uzbek (with Russian)", "uz-Cyrl": "Uzbek (Cyrillic)",
        "no-Bokmål": "Norwegian (Bokmål)", "no-Nynorsk": "Norwegian (Nynorsk)", "sr_latn": "Serbian (Latin)",
    ]

    public static let packs: [LanguagePack] = [
        LanguagePack(id: "fa", languages: ["fa"],
                     size: 35815690, sha256: "88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f"),
        LanguagePack(id: "en-ru-uk", languages: ["en", "ru", "uk"],
                     size: 33400935, sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"),
        LanguagePack(id: "ar", languages: ["ar", "ar-EG", "ar-Levantine", "ar-Gulf", "ar-IQ", "ar-MA", "ar-DZ", "ar-TN", "ar-LY", "ar-SD", "ar-YE", "ar-MR"],
                     size: 31288180, sha256: "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3"),
        LanguagePack(id: "tr-az", languages: ["tr", "az"],
                     size: 31313496, sha256: "8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78"),
        LanguagePack(id: "ku", languages: ["ku-Kurmanji", "ku-Sorani"],
                     size: 36787158, sha256: "142e1985f19571e75761fecd7d40d27d67f6c21090e4245cdebbb28205b08ae8"),
        LanguagePack(id: "fr-de", languages: ["fr", "de"],
                     size: 32274593, sha256: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226"),
        LanguagePack(id: "en-es-it-pt", languages: ["es", "it", "pt"],
                     size: 32201841, sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20"),
        LanguagePack(id: "zh", languages: ["zh-Hans", "zh-Hant"],
                     size: 37248428, sha256: "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59"),
        LanguagePack(id: "ja", languages: ["ja", "ja-Hira", "ja-Kana"],
                     size: 38764152, sha256: "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7"),
        LanguagePack(id: "ko", languages: ["ko"],
                     size: 37771646, sha256: "90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0"),
        LanguagePack(id: "hi-mr-ur", languages: ["hi", "hi-Deva", "mr", "mr-Deva", "ur"],
                     size: 31845582, sha256: "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed"),
        LanguagePack(id: "tg", languages: ["tg"],
                     size: 36742394, sha256: "362f72d70df36b7c7dfeb78b440165d2c3035468dcb39eed0997aa371ebe2f69"),
        LanguagePack(id: "uz", languages: ["uz-Latn", "uz-Latin-Russian", "uz-Cyrl"],
                     size: 34192838, sha256: "28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546"),
        LanguagePack(id: "tk", languages: ["tk"],
                     size: 36778359, sha256: "17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967"),
        LanguagePack(id: "he", languages: ["he"],
                     size: 37799563, sha256: "dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365"),
        LanguagePack(id: "ka-hy", languages: ["ka", "hy"],
                     size: 36813389, sha256: "28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b"),
        LanguagePack(id: "kk-ky", languages: ["kk", "ky"],
                     size: 37766858, sha256: "9af0bc3bb49824d7c5e02a9f81118b19d5d8984af75479a8ab18e8e0ccc7bd12"),
        LanguagePack(id: "tt-ba", languages: ["tt", "ba"],
                     size: 37754681, sha256: "3417ec872ce7cd9fff0935534a01d788d05b66d5c3e1b6c84f2b46d020442052"),
        LanguagePack(id: "nl-sv-no-da-is-af", languages: ["nl", "sv", "no-Bokmål", "no-Nynorsk", "da", "is", "af"],
                     size: 38278216, sha256: "f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234"),
        LanguagePack(id: "pl-cs-sk", languages: ["pl", "cs", "sk"],
                     size: 31813763, sha256: "66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd"),
        LanguagePack(id: "el", languages: ["el"],
                     size: 35845004, sha256: "d3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361"),
        LanguagePack(id: "ro-sq", languages: ["ro", "sq"],
                     size: 36809390, sha256: "3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91"),
        LanguagePack(id: "bg-sr-hr-bs-sl-mk", languages: ["bg", "sr", "sr_latn", "hr", "bs", "sl", "mk"],
                     size: 36792910, sha256: "5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189"),
        LanguagePack(id: "hu-fi-et", languages: ["hu", "fi", "et"],
                     size: 37774766, sha256: "1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353"),
        LanguagePack(id: "lt-lv", languages: ["lt", "lv"],
                     size: 36807639, sha256: "908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991"),
        LanguagePack(id: "be", languages: ["be"],
                     size: 36771925, sha256: "550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744"),
        LanguagePack(id: "id-ms", languages: ["id", "ms"],
                     size: 31307736, sha256: "5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac"),
        LanguagePack(id: "vi", languages: ["vi"],
                     size: 36794068, sha256: "57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe"),
        LanguagePack(id: "th-lo", languages: ["th", "lo"],
                     size: 36804870, sha256: "0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8"),
        LanguagePack(id: "en-km", languages: ["km"],
                     size: 30127841, sha256: "3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590"),
        LanguagePack(id: "my", languages: ["my"],
                     size: 35838550, sha256: "d0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce"),
        LanguagePack(id: "yue", languages: ["yue"],
                     size: 39728127, sha256: "8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e"),
        LanguagePack(id: "gu-bn-pa-si-or-as", languages: ["gu", "pa", "si", "or", "as"],
                     size: 38290793, sha256: "5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d"),
        LanguagePack(id: "bn", languages: ["bn"],
                     size: 35834382, sha256: "acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791"),
        LanguagePack(id: "ta-te-kn-ml", languages: ["ta", "te", "kn", "ml"],
                     size: 38749394, sha256: "650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853"),
        LanguagePack(id: "mn", languages: ["mn"],
                     size: 36715471, sha256: "4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295"),
        LanguagePack(id: "am", languages: ["am"],
                     size: 36730123, sha256: "51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827"),
    ]
}
