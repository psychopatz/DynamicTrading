-- Tagalog (TL) overlay pack for DynamicTrading caravan_banter stories &
-- interrupted-activity caravan greetings. Pure ASCII '-', Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    -- dt.caravan.watch_shift
    dt_cb_watch_night = {
        "Humahaba na ang mga anino sa tabi ng puno pagkagat ng dilim. Ayos ka pa ba sa kaliwa?",
        "Ang bagal talaga ng bantay sa gabi. May naririnig ka bang kaluskos sa gilid?",
    },
    dt_cb_watch_rain = {
        "Nilulunod ng ulan ang tunog ng yapak. Higpitan ang hawak at bantayan ang kanal.",
        "Ayaw ko talagang magbantay sa ulan - tahimik na nakakalapit ang mga patay.",
    },
    dt_cb_watch_fallback = {
        "Tahimik ang gilid ng puno nitong dalawampung minuto. Halos nakakakaba pa nga.",
        "Bantay sa kalsada - ako na bahala sa likuran habang humihinga ka saglit.",
    },
    dt_cb_watch_r_steady_bond = {
        "Mabuting alam kong nasa likod kita rito. Magtatago ba tayo o susuyurin ang gilid?",
        "Laging kalmado. Ano ang plano kapag may gumalaw sa dulo ng daan?",
    },
    dt_cb_watch_r_steady = {
        "Sige. Sumipol ka nang mahina kapag may tumawid sa kalsada.",
        "Ayos. Magpapalit tayo ng turno pagkatapos ng isang oras.",
    },
    dt_cb_watch_r_rot = {
        "Salamat. Limang minutong pahinga lang at balik-bantay na ako.",
        "Malaking tulong iyan - sisigaw ako agad kapag may gumalaw.",
    },
    dt_cb_watch_r_tense = {
        "Tama ka. Pagkatapos ng kalakalan dito, aalis na rin tayo agad.",
        "Nakuha ko. Nakatali pa rin lahat ng bag para mabilis umalis.",
    },

    -- dt.caravan.meal_break
    dt_cb_meal_cold = {
        "Malamig na de-lata na naman - manhid na daliri ko para magreklamo pa.",
        "Ipapalit ko kalahati ng pako natin para sa isang mainit na lutong ulam ngayon.",
    },
    dt_cb_meal_fallback = {
        "Ayos pa naman ang rasyon natin ngayong biyahe, basta walang umubos ng prutas agad.",
        "Uminom ka na habang nakahinto tayo - tuyot ang susunod na kahabaan ng daan.",
    },
    dt_cb_meal_r_share_bond = {
        "Lagi mong inaalala ang grupo. Hatiin na kaya natin ang ekstrang rasyon ngayon?",
        "Mabuti ka talagang kasama. Ayusin na natin ang mga bag bago tumulak?",
    },
    dt_cb_meal_r_share = {
        "Maraming salamat. Kapag busog ang grupo, mas alerto lahat.",
        "Salamat - ang susunod na magandang makuha natin hati-hati ulit.",
    },
    dt_cb_meal_r_ledger = {
        "Kalma lang - sariling baon ko ito, hindi ang paninda natin.",
        "Sige na. Nakakandado naman ang kahon ng paninda.",
    },
    dt_cb_meal_r_quick = {
        "Halos tapos na ako. Nasa tuhod ko lang ang baril ko.",
        "Sige. Dalawang subo na lang at tayo na ulit ako.",
    },

    -- dt.caravan.road_packing
    dt_cb_road_pack = {
        "Nakatali na ang mga bag at higaan - malapit na tayong umalis.",
        "Bilangin ulit ang mga kahon bago tayo lumabas sa kalsada.",
    },
    dt_cb_road_fallback = {
        "Sa susunod na bayan siguradong naghahanap sila ng baterya at malinis na benda.",
        "Puno na naman ng sirang sasakyan ang daan patimog - hahaba ang lakad natin.",
    },
    dt_cb_road_r_pace_bond = {
        "Pareho pa rin tayo ng isip. Silipin muna natin ang gilid bago umalis?",
        "Ayos ang lakad kapag ikaw nasa unahan. Ano ang susunod nating galaw?",
    },
    dt_cb_road_r_pace = {
        "Sige. Ako na ang mauuna sa mga kurba.",
        "Tama. Balanse na ang mga bag at handa nang umalis.",
    },
    dt_cb_road_r_profit = {
        "Sana may tuyong medyas at malinis na bala silang ipapalit doon.",
        "Mas maayos na ang listahan natin sa bawat hinto na nakakaligtas tayo.",
    },
    dt_cb_road_r_push = {
        "Teka lang - walang may gustong mapagod nang sobra ang grupo.",
        "Sige, huminga muna tayo bago magbuhat. Huwag lang mainit ang ulo.",
    },

    -- DT interrupted-activity greeting overrides
    dt_int_trader_eating = {
        "Sandali - ibaba ko lang itong lata bago tayo mag-usap ng presyo.",
        "Naabutan mo akong kumakain sa tabi ng mga bag. Sige, ano ang bibilhin mo?",
    },
    dt_int_guard_eating = {
        "Dalawang segundo lang, lunukin ko lang ito - ipakita mo lang ang kamay mo.",
        "Kumakain lang saglit habang pahinga sa bantay. Ano ang kailangan mo sa karaban?",
    },
    dt_int_guard_watch = {
        "Naka-bantay ako para sa karaban - bilisan mo lang para nakatingin pa rin ako sa daan.",
        "Naka-duty pa ako rito. Kausapin mo ang negosyante kung bibili ka, kung hindi bilisan mo lang.",
    },
    dt_int_trader_packing = {
        "Tinatali na namin ang mga kahon para umalis - bilisan mo lang ang usapan.",
        "Kalahati ng gamit nakatali na. Sabihin mo na ang kailangan mo bago kami lumakad.",
    },
})

return true
