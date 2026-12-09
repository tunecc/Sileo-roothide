import Foundation

@main
enum DetailTranslationChecks {
    static func main() {
        let page: [String: Any] = [
            "class": "DepictionMarkdownView",
            "markdown": "- [Read](https://example.org) `pkg.id`"
        ]
        precondition(DepictionTranslation.texts(in: page) == ["Read"])
        let result = DepictionTranslation.replacing(page, with: ["Read": "阅读"], comparing: true)
        precondition(result["markdown"] as? String == "- [Read](https://example.org) `pkg.id`\n- [阅读](https://example.org) `pkg.id`")
        let cache = TranslationCache()
        cache.store(["Read": "阅读"], package: "a", pair: "en>zh")
        precondition(cache.translations(package: "a", pair: "en>zh")?["Read"] == "阅读")
        precondition(cache.translations(package: "a", pair: "en>de") == nil)
        precondition(cache.translations(package: "b", pair: "en>zh") == nil)
    }
}
