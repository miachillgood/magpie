import Foundation

enum StarterPacks {
    static let categories: [SceneType] = [.restaurant, .housing, .shopping]
    static let all: [WordPack] = [
        WordPack(title: String(localized: "咖啡店上班第一周"), summary: String(localized: "点单、奶类和外带时常用的表达。"), author: "Pickle", words: [
            PackWord(word: "takeaway", meaning: String(localized: "外带"), example: "Is that for here or takeaway?", translation: String(localized: "在这里喝还是外带？")),
            PackWord(word: "oat milk", meaning: String(localized: "燕麦奶"), example: "Would you like oat milk?", translation: String(localized: "你想换燕麦奶吗？")),
            PackWord(word: "an extra dollar", meaning: String(localized: "额外一块钱"), example: "Oat milk is an extra dollar.", translation: String(localized: "燕麦奶需要加一块钱。")),
            PackWord(word: "decaf", meaning: String(localized: "低咖啡因咖啡"), example: "Can I have a decaf flat white?", translation: String(localized: "能给我一杯低咖啡因馥芮白吗？")),
            PackWord(word: "on the side", meaning: String(localized: "另外放在旁边"), example: "Could I have the sauce on the side?", translation: String(localized: "酱可以单独放在旁边吗？"))]),
        WordPack(title: String(localized: "第一次看房"), summary: String(localized: "看房时听到的词，以及可以直接问的问题。"), author: "Pickle", words: [
            PackWord(word: "viewing", meaning: String(localized: "看房"), example: "Can I book a viewing?", translation: String(localized: "我可以预约看房吗？")),
            PackWord(word: "bond", meaning: String(localized: "租房押金"), example: "How much is the bond?", translation: String(localized: "押金是多少？")),
            PackWord(word: "furnished", meaning: String(localized: "配有家具的"), example: "Is the flat furnished?", translation: String(localized: "房子配家具吗？")),
            PackWord(word: "fixed-term", meaning: String(localized: "固定期限的"), example: "Is this a fixed-term tenancy?", translation: String(localized: "这是固定期限的租约吗？")),
            PackWord(word: "Are pets allowed?", meaning: String(localized: "允许养宠物吗？"), example: "Are pets allowed in this property?", translation: String(localized: "这套房子允许养宠物吗？"))]),
        WordPack(title: String(localized: "超市包装上写了什么"), summary: String(localized: "看懂标签，找到自己需要的商品。"), author: "Pickle", words: [
            PackWord(word: "ingredients", meaning: String(localized: "配料"), example: "Check the ingredients first.", translation: String(localized: "先检查配料。")),
            PackWord(word: "per serving", meaning: String(localized: "每份"), example: "This has five grams of sugar per serving.", translation: String(localized: "这每份含五克糖。")),
            PackWord(word: "keep refrigerated", meaning: String(localized: "请冷藏"), example: "Keep refrigerated after opening.", translation: String(localized: "开封后请冷藏。")),
            PackWord(word: "out of stock", meaning: String(localized: "缺货"), example: "Sorry, that item is out of stock.", translation: String(localized: "抱歉，那件商品缺货了。")),
            PackWord(word: "receipt", meaning: String(localized: "购物小票"), example: "Would you like a receipt?", translation: String(localized: "你需要小票吗？"))])
    ]
}
