local locale = require("bws_locale")
local languages = require("bws.vendor.CaretakerKitClient")._menuEntry.locales
local tag, calls = nil, 0
assert(locale.current() == locale.catalogs.en)
function StaticFindObject(path)
    calls = calls + 1
    assert(path == "/Script/Engine.Default__KismetInternationalizationLibrary")
    return {GetCurrentLanguage = function() return tag end}
end
assert(#languages == 14)
for _, language in ipairs(languages) do
    local code = language[1]
    tag = {ToString = function() return code end}
    local before = calls
    local text = assert(locale.catalogs[code])
    assert(locale.current() == text and calls == before + 1)
    for _, key in ipairs({"group", "range", "hint", "stock", "shortage", "Electric", "Water", "Gas", "Fuel"}) do
        local value = assert(text[key], code .. "." .. key)
        assert(value:find("%S") and utf8.len(value) and not value:find("�", 1, true))
    end
    assert(text.hint:find("10") and text.hint:find("200") and text.hint:find("%f[%d]5%f[%D]"))
end
for input, code in pairs({
    ["ES_latn_MX"] = "es-419", ["es-AR"] = "es-419", es = "es-ES",
    ["zh_CN"] = "zh-Hans", ["ja-JP"] = "ja", pt = "pt-BR", ["sv-SE"] = "sv-FI",
    ["uk-UA"] = "uk", ["ru_RU"] = "ru", [""] = "en", unknown = "en",
}) do
    tag = input
    assert(locale.code() == code, input)
end
tag = nil
assert(locale.code() == "en")
print("14 locales, regional aliases, missing API and fallback checks passed")
