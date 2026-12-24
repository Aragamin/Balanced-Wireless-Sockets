-- Use the same Unreal culture mapping for the builder and the settings page.
-- These two helpers are in the bundled, version-pinned SDK, even without a host.
local language = require("bws.vendor.CaretakerKitClient")._menuEntry
local locale = {}

-- Cable names are fallbacks only. Prefer the game's item text and ST_Cables.
locale.catalogs = {
    en = {
        group = "Wireless sockets", range = "Connection range",
        hint = "For new socket pairs. From 10 to 200 m in 5 m steps.",
        stock = "In backpack", shortage = "Short by",
        Electric = "Electric Cable", Gas = "Gas Cable", Water = "Water Cable", Fuel = "Fuel Cable",
    },
    de = {
        group = "Drahtlose Anschlüsse", range = "Reichweite",
        hint = "Für neue Verbindungen. 10 bis 200 m in Schritten von 5 m.",
        stock = "Im Rucksack", shortage = "Fehlend",
        Electric = "Stromkabel", Gas = "Gasleitung", Water = "Wasserleitung", Fuel = "Kraftstoffleitung",
    },
    ["es-ES"] = {
        group = "Tomas inalámbricas", range = "Alcance de la conexión",
        hint = "Para nuevas conexiones. De 10 a 200 m en pasos de 5 m.",
        stock = "En la mochila", shortage = "Faltan",
        Electric = "Cable eléctrico", Gas = "Conducto de gas", Water = "Conducto de agua", Fuel = "Conducto de combustible",
    },
    ["es-419"] = {
        group = "Conectores inalámbricos", range = "Alcance de conexión",
        hint = "Para conexiones nuevas. De 10 a 200 m en incrementos de 5 m.",
        stock = "En la mochila", shortage = "Faltan",
        Electric = "Cable eléctrico", Gas = "Manguera de gas", Water = "Manguera de agua", Fuel = "Manguera de combustible",
    },
    fi = {
        group = "Langattomat liitännät", range = "Kantama",
        hint = "Uusille yhteyksille. 10–200 m, säätöväli 5 m.",
        stock = "Repussa", shortage = "Puuttuu",
        Electric = "Sähkökaapeli", Gas = "Kaasuletku", Water = "Vesiletku", Fuel = "Polttoaineletku",
    },
    fr = {
        group = "Prises sans fil", range = "Portée de la connexion",
        hint = "Pour les nouvelles connexions. De 10 à 200 m par pas de 5 m.",
        stock = "Dans le sac", shortage = "Manque",
        Electric = "Câble électrique", Gas = "Tuyau de gaz", Water = "Tuyau d’eau", Fuel = "Tuyau de carburant",
    },
    it = {
        group = "Prese senza fili", range = "Portata della connessione",
        hint = "Per le nuove connessioni. Da 10 a 200 m a intervalli di 5 m.",
        stock = "Nello zaino", shortage = "Mancano",
        Electric = "Cavo elettrico", Gas = "Tubo del gas", Water = "Tubo dell’acqua", Fuel = "Tubo del carburante",
    },
    ja = {
        group = "ワイヤレスソケット", range = "接続距離",
        hint = "新しいペアのみ。10～200 m の範囲で 5 m 刻み。",
        stock = "所持数", shortage = "不足数",
        Electric = "電力ケーブル", Gas = "ガスホース", Water = "給水ホース", Fuel = "燃料ホース",
    },
    pl = {
        group = "Gniazda bezprzewodowe", range = "Zasięg połączenia",
        hint = "Dla nowych par gniazd. Od 10 do 200 m co 5 m.",
        stock = "W plecaku", shortage = "Brakuje",
        Electric = "Kabel elektryczny", Gas = "Przewód gazowy", Water = "Przewód wodny", Fuel = "Przewód paliwowy",
    },
    ["pt-BR"] = {
        group = "Tomadas sem fio", range = "Alcance da conexão",
        hint = "Para novas conexões. De 10 a 200 m em intervalos de 5 m.",
        stock = "Na mochila", shortage = "Faltam",
        Electric = "Cabo elétrico", Gas = "Mangueira de gás", Water = "Mangueira de água", Fuel = "Mangueira de combustível",
    },
    ru = {
        group = "Беспроводные розетки", range = "Дальность связи",
        hint = "Для новых пар розеток. От 10 до 200 м с шагом 5 м.",
        stock = "В рюкзаке", shortage = "Не хватает",
        Electric = "Электрокабель", Gas = "Газовый шланг", Water = "Водяной шланг", Fuel = "Топливный шланг",
    },
    ["sv-FI"] = {
        group = "Trådlösa uttag", range = "Räckvidd",
        hint = "För nya anslutningar. Från 10 till 200 m i steg om 5 m.",
        stock = "I ryggsäcken", shortage = "Saknas",
        Electric = "Elkabel", Gas = "Gasslang", Water = "Vattenslang", Fuel = "Bränsleslang",
    },
    uk = {
        group = "Бездротові розетки", range = "Дальність з’єднання",
        hint = "Для нових пар розеток. Від 10 до 200 м із кроком 5 м.",
        stock = "У рюкзаку", shortage = "Бракує",
        Electric = "Електрокабель", Gas = "Газовий шланг", Water = "Водяний шланг", Fuel = "Паливний шланг",
    },
    ["zh-Hans"] = {
        group = "无线插座", range = "连接距离",
        hint = "仅限新配对。10 至 200 米，每次调整 5 米。",
        stock = "背包中", shortage = "还差",
        Electric = "电缆", Gas = "输气管", Water = "水管", Fuel = "燃油管",
    },
}

function locale.code()
    return language.resolveLanguage(language.gameLanguage())
end

function locale.current()
    return locale.catalogs[locale.code()] or locale.catalogs.en
end

return locale
